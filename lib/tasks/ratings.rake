namespace :ratings do
  desc "Queue current ratings in RATINGS_SCOPE (journal, profile, composition or scoring)"
  task reconcile_quality_scoring_policies: [ :environment, :confirm_policy_reconciliation ] do
    counts = Ratings::QualityScoring::EnqueueRatingQualityScoring.enqueue!(scope: ENV.fetch("RATINGS_SCOPE"))
    puts "eligible=#{counts.fetch(:eligible)} enqueued=#{counts.fetch(:enqueued)}"
  rescue StandardError => error
    abort "Rating quality reconciliation failed (#{error.class.name}). Earlier records may have committed. Safe to rerun."
  end

  desc "Queue individual refreshes for outdated Glutton Profiles and eligible pending evidence"
  task reconcile_glutton_profile_policies: [ :environment, :confirm_policy_reconciliation ] do
    counts = Ratings::TasteProfiling::ReconcileProfilePolicies.enqueue!(scope: ENV.fetch("PROFILE_SCOPE", "all"))
    puts "eligible=#{counts.fetch(:eligible)} enqueued=#{counts.fetch(:enqueued)}"
  rescue StandardError => error
    abort "Glutton Profile reconciliation failed (#{error.class.name}). Earlier records may have committed. Safe to rerun."
  end

  task confirm_policy_reconciliation: :environment do
    if Rails.env.production? && ENV["RATINGS_RECONCILIATION_APPROVED"] != "1"
      abort "Set RATINGS_RECONCILIATION_APPROVED=1 for an authorised production reconciliation."
    end
    ActiveRecord::Migration.check_all_pending!
  end
end
