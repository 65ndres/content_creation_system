namespace :social do
  desc "Put Facebook posts already scheduled in the studio on Facebook's own schedule"
  task schedule_on_facebook: :environment do
    targets = PostTarget.pending.joins(:post, :social_account)
                        .where(posts: { status: %w[scheduled publishing] }, social_accounts: { platform: "facebook" })
                        .where(scheduled_at: Time.current..)
    targets.each(&:sync_platform_schedule_later)
    puts "Queued #{targets.size} Facebook post(s) for Facebook's schedule."
  end
end
