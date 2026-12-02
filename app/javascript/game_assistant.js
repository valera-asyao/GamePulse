const modes = {
  watch: {
    label: "Уточнение (по желанию)",
    placeholder: "Например, только фильмы с детективным сюжетом",
    button: "Подобрать кино",
    waiting: "Подбираю…",
    heading: "Рекомендации",
    empty: "Здесь появятся фильмы и сериалы, похожие на игру.",
    icon: "fa-solid fa-film"
  },
  ask: {
    label: "Вопрос об игре",
    placeholder: "Например, сколько в игре играбельных героев?",
    button: "Задать вопрос",
    waiting: "Ищу ответ и проверяю источники…",
    heading: "Ответ об игре",
    empty: "Здесь появится ответ об игре со ссылками на найденные источники.",
    icon: "fa-regular fa-comment"
  }
}

for (const panel of document.querySelectorAll("[data-game-assistant]")) {
  const form = panel.querySelector("form")
  const controls = panel.querySelector("fieldset")
  const question = form.elements.assistant_question
  const label = question.labels[0]
  const status = panel.querySelector("[data-assistant-status]")
  const error = panel.querySelector("[data-assistant-error]")
  const retryButton = panel.querySelector("[data-assistant-retry]")
  const response = panel.querySelector("[data-assistant-response]")
  const empty = panel.querySelector("[data-assistant-empty]")
  const history = []
  const drafts = { watch: "", ask: "" }
  let activeMode = form.elements.mode.value
  let failedRequest

  function clearError() {
    error.textContent = ""
    retryButton.hidden = true
    failedRequest = undefined
  }

  function updateMode() {
    const mode = modes[activeMode]
    label.textContent = mode.label
    question.placeholder = mode.placeholder
    question.required = activeMode === "ask"
    panel.querySelector("[data-assistant-submit]").textContent = mode.button
    panel.querySelector("[data-assistant-empty-text]").textContent = mode.empty
    panel.querySelector("[data-assistant-empty-icon]").className = mode.icon
  }

  function renderReply(mode, submittedQuestion, reply) {
    panel.querySelector("[data-assistant-heading]").textContent = modes[mode].heading

    const asked = panel.querySelector("[data-assistant-asked]")
    asked.textContent = submittedQuestion
    asked.hidden = !submittedQuestion

    const answer = panel.querySelector("[data-assistant-answer]")
    answer.textContent = reply.answer
    answer.hidden = !reply.answer

    const picks = panel.querySelector("[data-assistant-picks]")
    picks.replaceChildren(...reply.recommendations.map(recommendationCard))
    picks.hidden = reply.recommendations.length === 0

    const sources = reply.sources || []
    const sourceSection = panel.querySelector("[data-assistant-sources]")
    sourceSection.querySelector("ol").replaceChildren(...sources.map(sourceLink))
    sourceSection.hidden = sources.length === 0

    empty.hidden = true
    response.hidden = false
  }

  async function send(payload) {
    clearError()
    controls.disabled = true
    controls.setAttribute("aria-busy", "true")
    status.textContent = modes[payload.mode].waiting

    try {
      const csrfToken = document.querySelector('meta[name="csrf-token"]').content
      const result = await fetch(form.action, {
        method: "POST",
        headers: {
          Accept: "application/json",
          "Content-Type": "application/json",
          "X-CSRF-Token": csrfToken
        },
        redirect: "follow",
        body: JSON.stringify(payload),
        signal: AbortSignal.timeout(26000)
      })
      if (result.redirected) {
        window.location.assign(result.url)
        return
      }
      const reply = await result.json()
      if (!result.ok) throw new Error(reply.error, { cause: "server" })

      renderReply(payload.mode, payload.assistant_question, reply)
      history.push(
        { role: "user", content: JSON.stringify({ mode: payload.mode, question: payload.assistant_question || "Что посмотреть?" }) },
        { role: "assistant", content: JSON.stringify({ answer: reply.answer, recommendations: reply.recommendations }) }
      )
      if (history.length > 6) history.splice(0, history.length - 6)
      question.value = ""
      status.textContent = "Ответ готов."
    } catch (failure) {
      status.textContent = ""
      error.textContent = failure.cause === "server" ? failure.message : "Помощник сейчас не отвечает. Попробуйте снова."
      failedRequest = payload
      retryButton.hidden = false
    } finally {
      controls.disabled = false
      controls.removeAttribute("aria-busy")
    }
  }

  form.addEventListener("change", (event) => {
    if (event.target.name !== "mode") return
    drafts[activeMode] = question.value
    activeMode = form.elements.mode.value
    question.value = drafts[activeMode]
    question.setCustomValidity("")
    clearError()
    updateMode()
  })

  question.addEventListener("input", () => {
    question.setCustomValidity("")
    clearError()
  })

  form.addEventListener("submit", (event) => {
    event.preventDefault()
    if (controls.disabled) return

    const text = question.value.trim()
    if (activeMode === "ask" && !text) {
      question.setCustomValidity("Введите вопрос об игре.")
      question.reportValidity()
      return
    }
    send({ mode: activeMode, assistant_question: text, assistant_history: [...history] })
  })

  retryButton.addEventListener("click", () => {
    if (failedRequest && !controls.disabled) send(failedRequest)
  })

  updateMode()
}

function recommendationCard(recommendation) {
  const item = document.createElement("li")
  const format = document.createElement("span")
  const title = document.createElement("h4")
  const reason = document.createElement("p")

  item.className = "assistant-pick"
  format.className = "assistant-format"
  format.textContent = recommendation.format === "film" ? "Фильм" : "Сериал"
  title.textContent = recommendation.title
  reason.textContent = recommendation.reason
  item.append(format, title, reason)
  return item
}

function sourceLink(source) {
  const item = document.createElement("li")
  const link = document.createElement("a")

  item.value = source.number
  link.textContent = source.title
  link.href = source.url
  link.target = "_blank"
  link.rel = "noopener noreferrer"
  item.append(link)
  return item
}
