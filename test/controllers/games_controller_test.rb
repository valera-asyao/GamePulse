require "test_helper"

class GamesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @genre = Genre.create!(name: "RPG", slug: "rpg")
    @game = Game.create!(title: "The Witcher 3", slug: "the-witcher-3", release_date: 5.years.ago, popularity_score: 10.0, average_rating: 9.5, ratings_count: 5)
    GameGenre.create!(game: @game, genre: @genre)
    @user = users(:one)
  end

  test "should get games catalog" do
    get root_url
    assert_response :success
    assert_select "h2", text: /Каталог видеоигр/
    assert_select "a", text: /The Witcher 3/
  end

  test "displays Steam score and store price in the catalog and on the game page" do
    @game.update!(steam_app_id: 292030, steam_review_percentage: 86, steam_reviews_checked_at: Time.current,
      store_offer: { status: "paid", label: "$9.99", shop: "Steam", url: "https://store.steampowered.com/app/292030/",
                     region: SteamCatalog.region, checked_at: Time.current.iso8601 })

    get root_url
    assert_select ".game-card .store-facts" do
      assert_select "dt", text: "Цена · Steam"
      assert_select "dd", text: "$9.99"
      assert_select "dd", text: "86%"
    end

    get game_url(@game)
    assert_select ".store-facts--detail dd", text: "86%"
    assert_select ".store-facts--detail dd", text: "положительных за всё время"
    assert_select ".store-link[href='https://store.steampowered.com/app/292030/']"
    assert_select ".detail-facts .gamepulse-rating", text: "Пока нет оценок GamePulse"
    Interaction.create!(game: @game, user: @user, rating: 9)
    get game_url(@game)
    assert_select ".detail-facts .gamepulse-rating strong", text: "9,0/10"
    assert_select ".detail-facts .rating-vote-count", text: /1/
    assert_select ".store-facts--detail dd", text: "86%"
  end

  test "should filter games by genre" do
    get games_url(genre: "rpg")
    assert_response :success
    assert_select "a", text: /The Witcher 3/
  end

  test "should search games" do
    get games_url(q: "witcher")
    assert_response :success
    assert_select "a", text: /The Witcher 3/
  end

  test "search, genre and sort can be combined with counts for filtered results" do
    Game.create!(title: "Witcher Spin-off")
    get games_url(q: "witcher")
    assert_select ".catalog-heading p", text: /Найдено игр: 2/
    genre_link = css_select(".filter-list a").find { |link| link.text == "RPG" }
    get genre_link["href"]
    assert_select ".catalog-heading p", text: /Найдено игр: 1/
    assert_select ".catalog-sort input[name=q][value=witcher]"
    assert_select ".catalog-sort input[name=genre][value=rpg]"
    get games_url(q: "witcher", genre: "rpg", sort: "top_rated")
    assert_select "#sort option[selected][value=top_rated]"
    assert_select ".game-card", count: 1
    get games_url(q: "missing", genre: "rpg")
    assert_select ".catalog-heading p", text: /Найдено игр: 0/
    assert_select ".empty-state a[href=?]", games_path
  end

  test "should show game page and increment views" do
    assert_difference -> { @game.reload.views_count }, 1 do
      get game_url(@game)
      assert_response :success
      assert_select "h1", text: /The Witcher 3/
    end
  end

  test "only signed in visitors subscribe to live likes" do
    target = ActionView::RecordIdentifier.dom_id(@game, :likes_count)
    get game_url(@game)
    assert_select ".detail-community .game-likes-tally[role=status] strong##{target}", text: "0"
    assert_select "turbo-cable-stream-source", count: 0
    assert_select "turbo-frame", count: 0

    post session_url, params: { email_address: @user.email_address, password: "password" }
    get game_url(@game)
    assert_select "turbo-cable-stream-source[channel='Turbo::StreamsChannel']", count: 1
    assert_select "turbo-frame#game_interaction_#{@game.id} form", count: 1
    assert_select "form[data-game-like] button[aria-pressed=false]", count: 1
    assert_select "turbo-frame input[name='interaction[liked]']", count: 0
  end

  test "should get recommended tab when unauthenticated" do
    get games_url(tab: "recommended")
    assert_response :success
    assert_select "h3", text: /Персональные рекомендации для вас/
  end

  test "should get recommended tab when authenticated" do
    post session_url, params: { email_address: @user.email_address, password: "password" }
    get games_url(tab: "recommended")
    assert_response :success
  end
end
