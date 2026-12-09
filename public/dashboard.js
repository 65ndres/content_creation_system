(function () {
  const csrf = document.querySelector('meta[name="csrf-token"]')?.content || "";

  function setStatus(el, message, isError) {
    if (!el) return;
    el.textContent = message;
    el.classList.toggle("is-error", Boolean(isError));
  }

  async function postJson(url, body) {
    const response = await fetch(url, {
      method: "POST",
      credentials: "same-origin",
      headers: {
        "Content-Type": "application/json",
        Accept: "application/json",
        "X-CSRF-Token": csrf
      },
      body: JSON.stringify(body)
    });

    const data = await response.json().catch(() => ({}));
    if (!response.ok) {
      throw new Error(data.error || data.exception || "Request failed");
    }
    return data;
  }

  function initComposer(root) {
    const kind = root.dataset.composer;
    const promptEl = root.querySelector("[data-prompt]");
    const resultEl = root.querySelector("[data-result]");
    const generateBtn = root.querySelector("[data-generate]");
    const saveBtn = root.querySelector("[data-save]");
    const statusEl = root.querySelector("[data-status]");
    const saveStatusEl = root.querySelector("[data-save-status]");

    generateBtn?.addEventListener("click", async () => {
      const prompt = promptEl.value.trim();
      if (!prompt) {
        setStatus(statusEl, "Type something in the box first.", true);
        promptEl.focus();
        return;
      }

      generateBtn.disabled = true;
      setStatus(statusEl, "Sending to ChatGPT… this can take a minute.");

      try {
        const data = await postJson(root.dataset.generateUrl, { prompt });
        resultEl.hidden = false;
        setStatus(saveStatusEl, "");

        if (kind === "source") {
          const textEl = root.querySelector("[data-source-text]");
          textEl.value = data.text || "";
          setStatus(statusEl, "Source drafted. Edit it below if you want, then save.");
          textEl.focus();
        } else {
          root.querySelector("[data-name]").value = data.name || "";
          root.querySelector("[data-story-prompt]").value = data.story_prompt_text || "";
          root.querySelector("[data-scenes-prompt]").value = data.scenes_json_prompts || "";
          root.querySelector("[data-visual-style]").value = data.visual_style || "";
          setStatus(statusEl, "Story type drafted. Edit it below if you want, then save.");
          root.querySelector("[data-name]").focus();
        }
      } catch (error) {
        setStatus(statusEl, error.message, true);
      } finally {
        generateBtn.disabled = false;
      }
    });

    // New source: today's Serenity verse and explanation go straight into the source box.
    const verseBtn = root.querySelector("[data-verse]");
    verseBtn?.addEventListener("click", async () => {
      const locale = root.querySelector("[data-verse-locale]")?.value || "en";
      verseBtn.disabled = true;
      setStatus(statusEl, "Fetching the verse of the day from Serenity…");

      try {
        const url = root.dataset.verseUrl + "?locale=" + encodeURIComponent(locale);
        const response = await fetch(url, { credentials: "same-origin", headers: { Accept: "application/json" } });
        const data = await response.json().catch(() => ({}));
        if (!response.ok) throw new Error(data.error || "Request failed");

        resultEl.hidden = false;
        setStatus(saveStatusEl, "");
        const textEl = root.querySelector("[data-source-text]");
        textEl.value = data.text_for_source || "";
        setStatus(statusEl, "Verse of the day for " + data.shown_on + " (" + data.reference + "). Edit it below if you want, then save.");
        textEl.focus();
      } catch (error) {
        setStatus(statusEl, error.message, true);
      } finally {
        verseBtn.disabled = false;
      }
    });

    saveBtn?.addEventListener("click", async () => {
      let body;

      if (kind === "source") {
        const text = root.querySelector("[data-source-text]").value.trim();
        if (!text) {
          setStatus(saveStatusEl, "Source text is empty.", true);
          return;
        }
        body = { text };
      } else {
        const name = root.querySelector("[data-name]").value.trim();
        const storyPrompt = root.querySelector("[data-story-prompt]").value.trim();
        const scenesPrompt = root.querySelector("[data-scenes-prompt]").value.trim();
        if (!name || !storyPrompt || !scenesPrompt) {
          setStatus(saveStatusEl, "Name, story prompt, and scenes prompt are required.", true);
          return;
        }
        body = {
          name,
          story_prompt_text: storyPrompt,
          scenes_json_prompts: scenesPrompt,
          image_width: root.querySelector("[data-image-width]").value,
          image_height: root.querySelector("[data-image-height]").value,
          output_width: root.querySelector("[data-output-width]").value,
          output_height: root.querySelector("[data-output-height]").value,
          scene_text_min_chars: 70,
          scene_text_max_chars: 100
        };
        const voiceId = root.querySelector("[data-voice-id]")?.value.trim();
        if (voiceId) body.voice_id = voiceId;
        const visualStyle = root.querySelector("[data-visual-style]")?.value.trim();
        if (visualStyle) body.visual_style = visualStyle;
        const outroVideoId = root.querySelector("[data-outro-video]")?.value;
        if (outroVideoId) body.outro_video_id = outroVideoId;
      }

      saveBtn.disabled = true;
      setStatus(saveStatusEl, "Saving…");

      try {
        const data = await postJson(root.dataset.saveUrl, body);
        if (kind === "source") {
          setStatus(saveStatusEl, "Saved as source #" + data.id + ".");
        } else {
          setStatus(saveStatusEl, "Saved as story type #" + data.id + (data.name ? " · " + data.name : "") + ".");
        }
      } catch (error) {
        setStatus(saveStatusEl, error.message, true);
      } finally {
        saveBtn.disabled = false;
      }
    });
  }

  function initScenesToggle() {
    const button = document.querySelector("[data-scenes-toggle]");
    const scenes = document.querySelectorAll("details.scene");
    if (!button || scenes.length === 0) return;

    function allOpen() {
      return Array.from(scenes).every((scene) => scene.open);
    }

    function syncLabel() {
      button.textContent = allOpen() ? "Hide all scenes" : "Show all scenes";
    }

    button.addEventListener("click", () => {
      const nextOpen = !allOpen();
      scenes.forEach((scene) => {
        scene.open = nextOpen;
      });
      syncLabel();
    });

    scenes.forEach((scene) => scene.addEventListener("toggle", syncLabel));
    syncLabel();
  }

  document.querySelectorAll("[data-composer]").forEach(initComposer);
  initScenesToggle();
})();

// Story cards: play the finished video, muted, while the pointer or focus is on the card.
// preload="none" keeps the Stories page from fetching every video up front.
(() => {
  const reduceMotion = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
  if (reduceMotion) return;

  document.querySelectorAll("[data-hover-play]").forEach((video) => {
    const card = video.closest(".story-card");
    if (!card) return;

    const start = () => {
      video.play().then(() => video.classList.add("is-playing")).catch(() => {});
    };
    const stop = () => {
      video.classList.remove("is-playing");
      video.pause();
    };

    card.addEventListener("mouseenter", start);
    card.addEventListener("focus", start);
    card.addEventListener("mouseleave", stop);
    card.addEventListener("blur", stop);
  });
})();

// Calendar: drag a post to another day in its account's row to move it, or
// drag one waiting for approval from the tray onto any day to schedule it.
// The server decides the exact time; the page reloads to show it.
(() => {
  const cal = document.querySelector(".cal");
  if (!cal) return;

  const csrf = document.querySelector('meta[name="csrf-token"]')?.content || "";
  const status = document.querySelector("[data-cal-status]");
  let dragged = null;

  const canDrop = (cell) => {
    if (!dragged || !cell.dataset.dropDate) return false;
    if (dragged.dataset.moveUrl) return cell.dataset.account === dragged.dataset.account;
    return Boolean(dragged.dataset.dropUrl);
  };

  document.querySelectorAll(".cal-card[draggable='true']").forEach((card) => {
    card.addEventListener("dragstart", (event) => {
      dragged = card;
      card.classList.add("is-dragging");
      event.dataTransfer.effectAllowed = "move";
      event.dataTransfer.setData("text/plain", card.dataset.moveUrl || card.dataset.dropUrl);
      cal.classList.add(card.dataset.moveUrl ? "is-moving" : "is-scheduling");
      cal.querySelectorAll(".cal-cell").forEach((cell) => cell.classList.toggle("is-droppable", canDrop(cell)));
    });
    card.addEventListener("dragend", () => {
      card.classList.remove("is-dragging");
      cal.classList.remove("is-moving", "is-scheduling");
      cal.querySelectorAll(".cal-cell").forEach((cell) => cell.classList.remove("is-droppable", "is-over"));
      dragged = null;
    });
  });

  cal.querySelectorAll(".cal-cell").forEach((cell) => {
    cell.addEventListener("dragover", (event) => {
      if (!canDrop(cell)) return;
      event.preventDefault();
      event.dataTransfer.dropEffect = "move";
      cell.classList.add("is-over");
    });
    cell.addEventListener("dragleave", () => cell.classList.remove("is-over"));
    cell.addEventListener("drop", async (event) => {
      if (!canDrop(cell)) return;
      event.preventDefault();
      const card = dragged;
      const url = card.dataset.moveUrl || card.dataset.dropUrl;
      cell.classList.remove("is-over");
      cell.appendChild(card);
      card.classList.add("is-saving");
      if (status) status.textContent = "Saving…";

      try {
        const response = await fetch(url, {
          method: "POST",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json", Accept: "application/json", "X-CSRF-Token": csrf },
          body: JSON.stringify({ date: cell.dataset.dropDate })
        });
        const data = await response.json().catch(() => ({}));
        if (!response.ok) throw new Error(data.error || "Couldn't move the post.");
        window.location.reload();
      } catch (error) {
        if (status) {
          status.textContent = error.message;
          status.classList.add("is-error");
        }
        setTimeout(() => window.location.reload(), 2500);
      }
    });
  });
})();
