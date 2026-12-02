require "test_helper"

class GameAssistantsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @game = Game.create!(title: "Cyberpunk 2077")
  end

  test "signing in from the assistant returns to the game panel" do
    get game_url(@game)
    assert_select "#game-assistant a[href=?]", game_assistant_path(@game)
    assert_select "#game-assistant form", count: 0

    get game_assistant_url(@game)
    assert_redirected_to new_session_path

    sign_in
    assert_redirected_to game_assistant_url(@game)

    follow_redirect!
    assert_redirected_to game_path(@game, anchor: "game-assistant")
    follow_redirect!
    assert_select "#game-assistant form[action=?]", game_assistant_path(@game)
    assert_select "#game-assistant input[name=mode]", count: 2
  end

  test "an unsigned visitor cannot use the provider" do
    post game_assistant_url(@game), params: { mode: "watch", assistant_question: "" }, as: :json
    assert_redirected_to new_session_path
  end

  test "missing and oversized questions are rejected before calling the provider" do
    sign_in

    [ "", " ", "а" * 501, { invalid: "shape" } ].each do |question|
      post game_assistant_url(@game), params: { mode: "ask", assistant_question: question }, as: :json
      assert_response :unprocessable_entity
      assert response.parsed_body["error"].present?
    end
  end

  private

  def sign_in
    post session_url, params: { email_address: users(:one).email_address, password: "password" }
  end
end
