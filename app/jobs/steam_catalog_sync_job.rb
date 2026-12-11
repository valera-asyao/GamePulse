class SteamCatalogSyncJob < ApplicationJob
  queue_as :default

  def self.schedule
    return unless Rails.cache.write("steam-catalog-sync-scheduled", true, expires_in: 30.minutes, unless_exist: true)

    perform_later
  end

  def perform(app_id: nil, force: false)
    File.open(Rails.root.join("storage/steam-catalog-sync.lock"), "a") do |lock|
      return false unless lock.flock(File::LOCK_EX | File::LOCK_NB)

      catalog = SteamCatalog.new
      games = Game.where.not(steam_app_id: nil)
      games = games.where(steam_app_id: app_id) if app_id
      games.find_each { |game| catalog.refresh(game, force: force) }
    end
    true
  end
end
