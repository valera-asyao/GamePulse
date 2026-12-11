namespace :steam do
  desc "Refresh Steam prices and reviews (optionally set APP_ID to refresh one game)"
  task sync: :environment do
    completed = SteamCatalogSyncJob.perform_now(app_id: ENV["APP_ID"].presence, force: true)
    puts(completed ? "Steam catalog refresh finished. See the Rails log for provider errors." : "A Steam catalog refresh is already running.")
  end
end
