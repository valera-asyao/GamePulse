class AddSteamCatalogDataToGames < ActiveRecord::Migration[8.1]
  class CatalogGame < ActiveRecord::Base
    self.table_name = "games"
  end

  def up
    add_column :games, :steam_app_id, :integer
    add_column :games, :steam_review_percentage, :integer
    add_column :games, :steam_reviews_checked_at, :datetime
    add_column :games, :store_offer, :json

    CatalogGame.reset_column_information
    seeded_games = JSON.parse(File.read(Rails.root.join("db/seeds/steam_games.json")))
    steam_covers = seeded_games.to_h { |game| [ game.fetch("slug"), game["image_url"] ] }

    CatalogGame.find_each do |game|
      image_url = steam_covers.fetch(game.slug, game.image_url).to_s
      app_id = image_url[%r{\Ahttps://shared\.steamstatic\.com/store_item_assets/steam/apps/(\d+)/}, 1]
      game.update_columns(steam_app_id: app_id.to_i) if app_id
    end
  end

  def down
    remove_columns :games, :steam_app_id, :steam_review_percentage, :steam_reviews_checked_at, :store_offer
  end
end
