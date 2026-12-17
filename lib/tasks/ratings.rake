namespace :ratings do
  desc "Queue eligible ratings with outdated assessment policies"
  task reconcile_quality_assessment_policies: [ :environment, :confirm_policy_reconciliation ] do
    counts = Ratings::QualityScoring::EnqueueRatingQualityReassessments.enqueue!
    puts "eligible=#{counts.fetch(:eligible)} enqueued=#{counts.fetch(:enqueued)}"
  rescue StandardError => error
    abort "Rating quality reconciliation failed (#{error.class.name}). Earlier records may have committed. Safe to rerun."
  end

  desc "Queue individual refreshes for outdated Glutton Profiles and eligible pending evidence"
  task reconcile_glutton_profile_policies: [ :environment, :confirm_policy_reconciliation ] do
    counts = Ratings::TasteProfiling::ReconcileProfilePolicies.enqueue!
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
