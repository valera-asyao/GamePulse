import { Turbo } from "@hotwired/turbo-rails"
import "game_assistant"

Turbo.session.drive = false

document.addEventListener("submit", async (event) => {
  const form = event.target
  if (!form.matches("[data-game-like]")) return

  event.preventDefault()
  const button = form.querySelector("button")
  if (button.getAttribute("aria-disabled") === "true") return

  const like = form.elements.namedItem("liked")
  const widget = form.closest(".detail-like")
  const error = widget.querySelector(".like-error")
  const count = widget.querySelector(".game-likes-tally strong")
  error.hidden = true
  button.setAttribute("aria-disabled", "true")
  button.setAttribute("aria-busy", "true")

  try {
    const response = await fetch(form.action, {
      method: "PATCH",
      headers: { Accept: "application/json", "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]').content },
      body: new URLSearchParams({ liked: like.value })
    })
    if (!response.ok || response.redirected) throw new Error("Like request failed")
    const result = await response.json()
    button.setAttribute("aria-pressed", String(result.liked))
    like.value = result.liked ? "0" : "1"
    if (count.isConnected) count.textContent = result.count
  } catch {
    error.textContent = "Не удалось сохранить лайк. Попробуйте ещё раз."
    error.hidden = false
  } finally {
    button.removeAttribute("aria-disabled")
    button.removeAttribute("aria-busy")
  }
})
