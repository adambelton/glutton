namespace :release do
  desc "Enqueue the registered post-deploy jobs for the verified production commit"
  task :enqueue_post_deploy, [ :commit ] => :environment do |_task, args|
    abort "Post-deploy jobs require Rails production" unless Rails.env.production?

    checked = Foundation::EnqueuePostDeployJobs.call(expected_commit: args[:commit], deployed_commit: ENV["RENDER_GIT_COMMIT"])
    puts(checked ? "Post-deploy check complete" : "Post-deploy check already completed for this commit")
  end
end
