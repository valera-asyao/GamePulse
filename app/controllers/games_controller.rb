class GamesController < ApplicationController
  SORTS = {
    "popular" => "Популярные",
    "top_rated" => "Оценка GamePulse",
    "recent" => "Сначала новые",
    "title" => "По названию"
  }.freeze

  allow_unauthenticated_access only: %i[index show]
  after_action -> { SteamCatalogSyncJob.schedule }, only: %i[index show]

  def index
    @genres = Genre.order(:name).to_a
    @selected_genre = @genres.find { |genre| genre.slug == params[:genre] }
    @tab = params[:tab] == "recommended" ? "recommended" : "all"
    @query = params[:q].to_s.strip.presence
    @sort = SORTS.key?(params[:sort]) ? params[:sort] : "popular"
    @catalog_filters = { q: @query, genre: @selected_genre&.slug, sort: (@sort unless @sort == "popular"),
                         tab: (@tab if @tab == "recommended") }.compact

    scope = Game.includes(:genres, :rated_interactions)
    scope = scope.joins(:genres).where(genres: { id: @selected_genre.id }) if @selected_genre
    if @query
      query = "%#{Game.sanitize_sql_like(@query.downcase, "!")}%"
      scope = scope.where("LOWER(games.title) LIKE ? ESCAPE '!' OR LOWER(games.description) LIKE ? ESCAPE '!'", query, query)
    end

    @games = @tab == "recommended" ? recommended_games(scope) : sorted_games(scope)
    @games.load
    if current_user
      @personal_ratings = current_user.interactions.where(game_id: @games.map(&:id)).pluck(:game_id, :rating).to_h
    end
  end

  def show
    @game = Game.find_by!(slug: params[:id])
    @game.increment!(:views_count, touch: false)
    @interaction = current_user.interactions.find_or_initialize_by(game: @game) if authenticated?
    @similar_games = @game.similar_games(4).includes(:genres, :rated_interactions)
  end

  private

  def recommended_games(scope)
    return scope.none unless current_user

    @recommendations_by_game = current_user.user_recommendations.order(score: :desc).index_by(&:game_id)
    if @recommendations_by_game.empty? && current_user.interactions.any?
      RecommendationEngine.calculate_for(current_user)
      @recommendations_by_game = current_user.user_recommendations.order(score: :desc).index_by(&:game_id)
    end
    scope.in_order_of(:id, @recommendations_by_game.keys)
  end

  def sorted_games(scope)
    case @sort
    when "top_rated" then scope.by_gamepulse_rating
    when "recent" then scope.recent
    when "title" then scope.order(:title)
    else scope.popular
    end.order("games.id ASC")
  end
end
