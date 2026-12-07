class RatingsController < ApplicationController
  RETURN_DESTINATIONS = %w[film flow history].freeze

  allow_unauthenticated_access only: :feedback

  rescue_from Identity::Errors::Required, Identity::Errors::Unavailable do
    render ::Views::Ratings::SignedOut.new, status: :unauthorized
  end
  rescue_from Ratings::Errors::FilmUnavailable do |error|
    @error = error.message
    render ::Views::Ratings::Unavailable.new(error: @error), status: :not_found
  end
  rescue_from Ratings::Errors::AlreadyRated, Ratings::Errors::DismissalUnavailable, Ratings::Errors::RevisionUnavailable do |error|
    @error = error.message
    render ::Views::Ratings::Unavailable.new(error: @error), status: :conflict
  end

  rescue_from Ratings::Errors::InitialRatingFilmSelectionUnavailable do |error|
    render ::Views::Ratings::Unavailable.new(error: error.message), status: :conflict
  end

  def new
    @requested_film_id = film_id_param if params.key?(:film_id)
    if @requested_film_id.present?
      return reopen_history_film if history_entry?

      @rating_film = Ratings::CandidateSelection::PrepareCandidate.call(user_id: current_user.id, film_id: @requested_film_id)
    elsif Ratings::CandidateSelection::InitialRatingFilmSelection.available?(user: current_user)
      return render ::Views::Ratings::RatingStartOptions.new
    else
      load_next_candidate
    end
    render_new
  end

  def choose_films
    return redirect_to new_rating_path unless Ratings::CandidateSelection::InitialRatingFilmSelection.available?(user: current_user)

    page = page_number
    return head :bad_request unless page
    return render_picker if page == 1

    catalogue = Ratings::CandidateSelection::BrowseInitialRatingFilms.call(user: current_user, page:)
    render ::Ratings::RatingFilmChoicesFrame.new(catalogue:)
  end

  def history
    page = page_number
    filter = params.fetch(:filter, "all")
    return head :bad_request unless page.present? && Ratings::RatingRecording::BrowseHistory::FILTERS.include?(filter)

    history = Ratings::RatingRecording::BrowseHistory.call(user_id: current_user.id, page:, filter:,
      with_profile_changes: current_user.can_view_account?)
    if page > history.total_pages
      return redirect_to history_rating_path(page: (history.total_pages if history.total_pages > 1), filter: (filter unless filter == "all"))
    end

    render ::Views::Ratings::History.new(history:)
  end

  def feedback
    return head :unauthorized unless current_user.present?
    return head :forbidden unless current_user.can_view_account?

    started_at = past_timestamp(params[:flow_started_at])
    render activity_sidebar(started_at:)
  end

  def queue_films
    film_ids = selected_film_ids
    raise Ratings::Errors::InsufficientFilmSelection unless film_ids.present?

    Ratings::CandidateSelection::ChooseInitialRatingFilms.queue!(user_id: current_user.id, film_ids:)
    redirect_to new_rating_path, status: :see_other
  rescue Ratings::Errors::InsufficientFilmSelection => error
    render_picker(error: error.message, status: :unprocessable_entity)
  end

  def surprise
    load_next_candidate
    if @rating_film.present?
      redirect_to new_rating_path, status: :see_other
    else
      render_new
    end
  end

  def create
    @requested_film_id = film_id_param if params.key?(:film_id)
    read_rating_input
    rating = Ratings::RatingRecording::SubmitRating.call(user_id: current_user.id, rating_film_id: rating_film_id_param,
      value: @value, notes: @notes)
    continue_rating_flow if @requested_film_id.blank? || return_to == "flow"
    destination = @requested_film_id.present? ? rating_return_path(film_id: rating.rating_film.film_id) : new_rating_path
    redirect_to destination, notice: saved_rating_notice(rating), status: :see_other
  rescue ActiveRecord::RecordInvalid => error
    @errors = error.record.errors.full_messages
    render_invalid_rating
  rescue Ratings::Errors::InvalidNotes => error
    @errors = [ error.message ]
    render_invalid_rating
  end

  def edit
    rating = Ratings::RatingRecording::FindCurrentRating.call(user_id: current_user.id, film_id: film_id_param)
    render_rating_editor(rating)
  end

  def update
    @previous_rating_id = previous_rating_id_param
    read_rating_input
    rating = Ratings::RatingRecording::ReviseRating.call(user_id: current_user.id, rating_film_id: rating_film_id_param,
      previous_rating_id: @previous_rating_id, value: @value, notes: @notes)
    continue_rating_flow if return_to == "flow"
    redirect_to rating_return_path(film_id: rating.rating_film.film_id), notice: saved_rating_notice(rating), status: :see_other
  rescue ActiveRecord::RecordInvalid => error
    @errors = error.record.errors.full_messages
    render_invalid_revision
  rescue Ratings::Errors::InvalidNotes => error
    @errors = [ error.message ]
    render_invalid_revision
  rescue Ratings::Errors::StaleRating => error
    @rating_film = Ratings::CandidateSelection::FindCandidate.call(user_id: current_user.id, rating_film_id: rating_film_id_param)
    @error = error.message
    started_at = editor_start
    render ::Views::Ratings::Stale.new(error: @error, back_to: rating_return_path, back_label: rating_return_label,
      reopen_path: reopen_editor_path, sidebar: editor_sidebar(started_at:)), status: :conflict
  end

  def dismiss
    reopened = history_entry?
    Ratings::CandidateSelection::Dismiss.call(user_id: current_user.id, rating_film_id: rating_film_id_param, reopened:)
    continue_rating_flow
    redirect_to(reopened ? rating_return_path : new_rating_path, status: :see_other)
  end

  private

  def saved_rating_notice(rating)
    t(rating.notes.present? ? "ratings.browser.saved_with_notes" : "ratings.browser.saved")
  end

  def watched_library_path
    library_path(view: Library::CollectionManagement::BrowseFilmCollection::Views::WATCHED)
  end

  def return_to
    destination = params[:return_to]
    destination if RETURN_DESTINATIONS.include?(destination)
  end

  def history_entry?
    %w[history flow].include?(return_to)
  end

  def reopen_history_film
    @rating_film = Ratings::RatingRecording::BrowseHistory.find_film(user_id: current_user.id, film_id: @requested_film_id)
    if @rating_film.current_rating.present?
      redirect_to reopen_editor_path
    else
      render_new
    end
  end

  def reopen_editor_path
    edit_rating_path(film_id: @rating_film.film_id, return_to:,
      flow_started_at: past_timestamp(params[:flow_started_at])&.iso8601(6))
  end

  def rating_return_path(film_id: @rating_film&.film_id)
    return registry_film_path(film_id) if return_to == "film" && film_id.present?
    return new_rating_path if return_to == "flow"

    return_to == "history" ? history_rating_path : watched_library_path
  end

  def rating_return_label
    key = case return_to
    when "film" then "ratings.browser.back_to_film"
    when "flow" then "ratings.activity.back_to_flow"
    when "history" then "ratings.activity.back_to_history"
    else "library.browser.return"
    end
    t(key)
  end

  def render_picker(error: nil, status: :ok)
    catalogue = Ratings::CandidateSelection::BrowseInitialRatingFilms.call(user: current_user, page: 1)
    render ::Views::Ratings::ChooseRatingFilms.new(catalogue:, error:), status:
  end

  def page_number
    page = params[:page]
    return 1 if page.nil? || page == ""

    page.to_i if page.is_a?(String) && page.match?(/\A[1-9]\d{0,6}\z/)
  end

  def selected_film_ids
    ids = params[:film_ids]
    return unless ids.is_a?(Array) && ids.all? { |id| id.is_a?(String) && id.match?(/\A[1-9]\d{0,18}\z/) }

    ids.map(&:to_i)
  end

  def load_next_candidate
    excluding_film_id = flash[:ratings_excluded_film_id]
    flash.delete(:ratings_excluded_film_id)
    @rating_film = Ratings::CandidateSelection::ReplenishRatingQueue.call(user_id: current_user.id, excluding_film_id:).first
  end

  def render_new(status: :ok)
    if @requested_film_id.blank? || return_to == "flow"
      started_at = sidebar_flow_start
      sidebar = activity_sidebar(started_at:)
    end
    if @requested_film_id.present? && @rating_film.present?
      back_to, back_label = rating_return_path, rating_return_label
    end
    render ::Views::Ratings::New.new(rating_film: @rating_film, requested_film_id: @requested_film_id,
      value: @value, notes: @notes, errors: @errors, flow_started_at: started_at&.iso8601(6),
      back_to:, back_label:, sidebar:, return_to:), status:
  end

  def sidebar_flow_start
    rating_flow_start || Time.current if current_user.can_view_account?
  end

  def activity_sidebar(started_at:)
    activity = rating_activity.call(since: started_at)
    history = activity.fetch(:recent_history)
    if activity.key?(:feedback)
      Ratings::RatingFeedback.new(feedback: activity.fetch(:feedback),
        flow_started_at: started_at&.iso8601(6), recent_history: history)
    else
      Ratings::ActivitySidebar.new(recent_history: history, rated_count: activity.fetch(:rated_count))
    end
  end

  def rating_flow_start
    return past_timestamp(params[:flow_started_at]) if return_to == "flow" || !request.get?

    carried_start = flash[:rating_flow_started_at]
    flash.delete(:rating_flow_started_at)
    past_timestamp(carried_start)
  end

  def past_timestamp(value)
    return unless value.is_a?(String)

    time = Time.iso8601(value)
    time if time <= Time.current
  rescue ArgumentError
    nil
  end

  def continue_rating_flow
    started_at = past_timestamp(params[:flow_started_at])
    flash[:rating_flow_started_at] = started_at.iso8601(6) if started_at.present?
  end

  def render_rating_editor(rating)
    @rating_film = rating.rating_film
    @saved_rating = rating
    @previous_rating_id = rating.id
    @value = rating.value
    @notes = rating.notes
    render_edit
  end

  def render_edit(status: :ok)
    started_at = editor_start
    sidebar = editor_sidebar(started_at:)
    render ::Views::Ratings::Edit.new(rating_film: @rating_film, previous_rating_id: @previous_rating_id,
      value: @value, notes: @notes, errors: @errors, saved_rating: @saved_rating,
      back_to: rating_return_path, back_label: rating_return_label, sidebar:,
      flow_started_at: (started_at&.iso8601(6) if sidebar.present?), return_to:), status:
  end

  def editor_start
    past_timestamp(params[:flow_started_at]) || Time.current if current_user.can_view_account?
  end

  def editor_sidebar(started_at:)
    recent_film = rating_activity.recent_history.any? { |entry| entry.film.id == @rating_film.film_id }
    if recent_film || return_to == "flow"
      activity_sidebar(started_at:)
    end
  end

  def rating_activity
    @rating_activity ||= Ratings::RatingRecording::ReadRatingActivity.new(viewer: current_user)
  end

  def read_rating_input
    @value = params[:value] if params[:value].is_a?(String)
    notes = params.fetch(:notes, "")
    raise Ratings::Errors::InvalidNotes unless notes.is_a?(String)

    @notes = notes
  end

  def previous_rating_id_param
    id = params[:previous_rating_id]
    raise Ratings::Errors::StaleRating unless id.is_a?(String) && id.match?(/\A[1-9]\d*\z/)

    id.to_i
  end

  def render_invalid_revision
    @rating_film, @saved_rating = Ratings::RatingRecording::FindRevisionBaseline.call(user_id: current_user.id,
      rating_film_id: rating_film_id_param, previous_rating_id: @previous_rating_id)
    render_edit(status: :unprocessable_entity)
  end

  def film_id_param
    id = params[:film_id]
    raise Ratings::Errors::FilmUnavailable unless id.is_a?(String) && id.match?(/\A[1-9]\d*\z/)

    id.to_i
  end

  def rating_film_id_param
    id = params[:rating_film_id]
    raise Ratings::Errors::FilmUnavailable unless id.is_a?(String) && id.match?(/\A[1-9]\d*\z/)

    id.to_i
  end

  def render_invalid_rating
    @rating_film = Ratings::CandidateSelection::FindCandidate.call(user_id: current_user.id, rating_film_id: rating_film_id_param)
    render_new(status: :unprocessable_entity)
  end
end
