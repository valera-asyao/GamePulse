class Game < ApplicationRecord
  has_many :game_genres, dependent: :destroy
  has_many :genres, through: :game_genres
  has_many :game_tags, dependent: :destroy
  has_many :tags, through: :game_tags
  has_many :interactions, dependent: :destroy
  has_many :users, through: :interactions
  has_many :user_recommendations, dependent: :destroy

  validates :title, presence: true
  validates :slug, presence: true, uniqueness: true

  before_validation :generate_slug, on: :create

  scope :popular, -> { order(popularity_score: :desc, ratings_count: :desc) }
  scope :top_rated, -> { where("ratings_count > 0").order(average_rating: :desc, ratings_count: :desc) }
  scope :recent, -> { order(release_date: :desc) }

  def self.steam_app_id_from_image(image_url)
    image_url.to_s[%r{\Ahttps://shared\.steamstatic\.com/store_item_assets/steam/apps/(\d+)/}, 1]&.to_i
  end

  def store_offer_for(region = SteamCatalog.region)
    store_offer if store_offer&.fetch("region", nil) == region
  end

  def steam_review_score
    return if steam_review_percentage.nil?

    whole, tenth = steam_review_percentage.divmod(10)
    tenth.zero? ? whole.to_s : "#{whole}.#{tenth}"
  end

  def to_param
    slug
  end

  def steam_percentage
    return nil unless steam_rating.present?
    (steam_rating * 10).round.clamp(0, 100)
  end

  def formatted_reviews_count
    cnt = (ratings_count || steam_reviews_count).to_i
    if cnt >= 1_000_000
      "#{(cnt / 1_000_000.0).round(1)}M"
    elsif cnt >= 1_000
      "#{(cnt / 1_000.0).round(0)}K"
    else
      cnt.to_s
    end
  end

  def likes_count
    interactions.where(liked: true).count
  end

  def update_metrics!
    valid_ratings = interactions.where.not(rating: nil).pluck(:rating)
    count = valid_ratings.size
    avg = if count > 0
            (valid_ratings.sum.to_f / count).round(1)
          else
            steam_rating.to_f > 0 ? steam_rating.round(1) : 0.0
          end

    display_count = count > 0 ? count : (steam_reviews_count.to_i)
    favorites_count = interactions.where(favorite: true).count

    # Popularity formula: weighted sum of views, ratings, likes, and favorites
    pop = (views_count * 0.1) + (count * 2.5) + (likes_count * 3.0) + (favorites_count * 4.0) + (avg * 1.5)

    update_columns(
      average_rating: avg,
      ratings_count: display_count,
      popularity_score: pop.round(2)
    )
  end

  # Find content-similar games based on shared genres and tags
  def similar_games(limit = 6)
    g_ids = genre_ids
    t_ids = tag_ids

    return Game.where.not(id: id).popular.limit(limit) if g_ids.empty? && t_ids.empty?

    Game.where.not(id: id)
        .left_joins(:game_genres, :game_tags)
        .where("game_genres.genre_id IN (?) OR game_tags.tag_id IN (?)", g_ids.presence || [ 0 ], t_ids.presence || [ 0 ])
        .group("games.id")
        .order(Arel.sql("COUNT(DISTINCT game_genres.genre_id) * 2 + COUNT(DISTINCT game_tags.tag_id) DESC, games.average_rating DESC"))
        .limit(limit)
  end

  private

  def generate_slug
    self.slug = title.parameterize if slug.blank? && title.present?
  end
end
