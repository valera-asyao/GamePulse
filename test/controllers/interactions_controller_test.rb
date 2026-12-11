require "test_helper"

class InteractionsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @game = Game.create!(title: "Cyberpunk 2077", slug: "cyberpunk-2077")
    @user = users(:one)
  end

  test "should require login to rate a game" do
    post game_interaction_url(@game), params: {
      interaction: { rating: 10, liked: true }
    }
    assert_redirected_to new_session_url
  end

  test "should create interaction when authenticated" do
    post session_url, params: { email_address: @user.email_address, password: "password" }
    assert_redirected_to root_url

    assert_difference("Interaction.count", 1) do
      post game_interaction_url(@game), params: {
        interaction: { rating: 9, liked: true, status: "completed", hours_played: 50 }
      }
    end

    assert_redirected_to game_url(@game)
    interaction = Interaction.find_by(user: @user, game: @game)
    assert_equal 9, interaction.rating
    assert interaction.liked
  end
  test "two users can set likes independently without resubmitting their ratings" do
    other = users(:two)
    Interaction.create!(game: @game, user: @user, rating: 7, hours_played: 12)

    get new_session_url(game: @game.slug)
    post session_url, params: { email_address: @user.email_address, password: "password" }
    assert_redirected_to game_url(@game)

    patch like_game_interaction_url(@game, format: :json), params: { liked: "1" }
    assert_response :success
    assert_equal({ "liked" => true, "count" => 1 }, response.parsed_body)

    second_session = open_session
    second_session.post session_url, params: { email_address: other.email_address, password: "password" }
    second_session.patch like_game_interaction_url(@game, format: :json), params: { liked: "1" }
    assert_equal({ "liked" => true, "count" => 2 }, second_session.response.parsed_body)

    patch like_game_interaction_url(@game, format: :json), params: { liked: "0" }
    assert_equal({ "liked" => false, "count" => 1 }, response.parsed_body)
    patch like_game_interaction_url(@game, format: :json), params: { liked: "0" }
    assert_equal 1, response.parsed_body["count"]
    assert_equal [7, 12], @game.interactions.find_by!(user: @user).slice(:rating, :hours_played).values
  end
end
