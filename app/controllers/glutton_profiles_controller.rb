class GluttonProfilesController < ApplicationController
  before_action :require_account_access
  before_action :require_superuser, only: :refresh

  def show
    assessment = params[:assessment]
    assessment_id = Integer(assessment, exception: false) if assessment.is_a?(String)
    rating = params[:rating_id]
    rating_id = Integer(rating, exception: false) if rating.is_a?(String)
    profile = Ratings::TasteProfiling::ViewTasteProfile.call(user_id: current_user.id,
      evaluation_id: assessment_id, since: activity_started_at, rating_id:, requested_scope: params[:qualities])
    render Views::GluttonProfiles::Show.new(profile:,
      can_refresh_taste_profile: current_user.superuser?)
  end

  def refresh
    job = Ratings::RefreshTasteProfilesJob.new(current_user.id)
    if job.enqueue
      redirect_to glutton_profile_path, status: :see_other, notice: t("account.refresh_queued")
    elsif job.enqueue_error.present?
      redirect_to glutton_profile_path, status: :see_other, alert: t("account.refresh_failed")
    else
      redirect_to glutton_profile_path, status: :see_other, notice: t("account.refresh_already_queued")
    end
  rescue ActiveJob::EnqueueError
    redirect_to glutton_profile_path, status: :see_other, alert: t("account.refresh_failed")
  end

  private

  def activity_started_at
    since = params[:since]
    return unless since.is_a?(String)

    time = Time.iso8601(since)
    time if time <= Time.current
  rescue ArgumentError
    nil
  end

  def require_account_access
    response.headers["Cache-Control"] = "no-store"
    head :forbidden unless current_user.can_view_account?
  end

  def require_superuser
    head :forbidden unless current_user.superuser?
  end
end
