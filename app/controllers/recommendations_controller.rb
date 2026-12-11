class RecommendationsController < ApplicationController
  after_action -> { SteamCatalogSyncJob.schedule }, only: :index

  def index
    @user = current_user
    @recommendations = @user.user_recommendations
                            .includes(game: [ :genres, :rated_interactions ])
                            .order(score: :desc)

    if @recommendations.empty? && @user.interactions.any?
      RecommendationEngine.calculate_for(@user)
      @recommendations.reload
    end

    @favorite_genres = @user.favorite_genres.limit(4)
    @interacted_count = @user.interactions.count
  end

  def refresh
    @user = current_user
    RecommendationEngine.calculate_for(@user)

    respond_to do |format|
      format.turbo_stream do
        @recommendations = @user.user_recommendations.includes(game: [ :genres, :rated_interactions ]).order(score: :desc)
        render turbo_stream: turbo_stream.replace("recommendations_container", partial: "recommendations/list", locals: { recommendations: @recommendations, refreshed: true })
      end
      format.html { redirect_to recommendations_path, notice: "Рекомендации успешно обновлены!" }
    end
  end
end
