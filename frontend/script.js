/* ==========================================================================
   Ayomide Obadina — portfolio behaviour
   Vanilla JS, no build step and no dependencies.
   ========================================================================== */
(function () {
  "use strict";

  var root = document.documentElement;

  /* ------------------------------------------------------------------------
     Public APIs (API Gateway REST API in front of DynamoDB and GitHub)
     ------------------------------------------------------------------------ */
  var VISITOR_API_URL = "https://mqzko4q3sh.execute-api.us-east-1.amazonaws.com/prod/count";
  var CONTRIB_API_URL = "https://mqzko4q3sh.execute-api.us-east-1.amazonaws.com/prod/contributions";
  var CONTRIB_CACHE_KEY = "contributions:ayo-d09:v2";
  var CONTRIB_CACHE_TTL = 6 * 60 * 60 * 1000;
  var MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];

  function fetchWithTimeout(url, options, timeoutMs) {
    var controller = typeof AbortController !== "undefined" ? new AbortController() : null;
    var timer = null;

    if (controller) {
      timer = window.setTimeout(function () {
        controller.abort();
      }, timeoutMs || 10000);
    }

    var requestOptions = options || {};
    requestOptions.signal = controller ? controller.signal : undefined;
    requestOptions.cache = "no-store";

    return fetch(url, requestOptions).finally(function () {
      if (timer) window.clearTimeout(timer);
    });
  }

  function fetchJson(url, timeoutMs) {
    return fetchWithTimeout(url, { headers: { Accept: "application/json" } }, timeoutMs).then(function (response) {
      if (!response.ok) {
        throw new Error("Request failed with status " + response.status);
      }
      return response.json();
    });
  }

  function fetchText(url, timeoutMs) {
    return fetchWithTimeout(url, { headers: { Accept: "text/html" } }, timeoutMs).then(function (response) {
      if (!response.ok) {
        throw new Error("Request failed with status " + response.status);
      }
      return response.text();
    });
  }

  /* ------------------------------------------------------------------------
     Theme toggle (initial class is applied inline in index.html)
     ------------------------------------------------------------------------ */
  var themeToggle = document.getElementById("theme-toggle");

  function syncThemeButton() {
    if (!themeToggle) return;
    var isDark = root.classList.contains("dark");
    var label = isDark ? "Switch to light theme" : "Switch to dark theme";
    themeToggle.setAttribute("aria-label", label);
    themeToggle.setAttribute("title", label);
  }

  syncThemeButton();

  if (themeToggle) {
    themeToggle.addEventListener("click", function () {
      var next = !root.classList.contains("dark");
      root.classList.toggle("dark", next);
      syncThemeButton();
      try {
        localStorage.setItem("theme", next ? "dark" : "light");
      } catch (e) {
        /* storage may be blocked; the theme still toggles for this visit */
      }
    });
  }

  /* ------------------------------------------------------------------------
     Contact composer (opens a pre-filled mailto draft)
     ------------------------------------------------------------------------ */
  var messageToggle = document.getElementById("message-toggle");
  var composerWrap = document.getElementById("composer");
  var messageInput = document.getElementById("message-input");
  var messageSend = document.getElementById("message-send");

  if (messageToggle && composerWrap) {
    messageToggle.addEventListener("click", function () {
      var open = messageToggle.getAttribute("aria-expanded") !== "true";
      messageToggle.setAttribute("aria-expanded", String(open));
      composerWrap.classList.toggle("open", open);
      composerWrap.inert = !open;
      if (open && messageInput) {
        messageInput.focus();
      }
    });
  }

  if (messageSend && messageInput) {
    messageSend.addEventListener("click", function () {
      var text = messageInput.value.trim() || "Hi Ayomide,";
      window.location.href = "mailto:aobadina6@gmail.com?subject=" +
        encodeURIComponent("Portfolio enquiry") + "&body=" + encodeURIComponent(text);
    });
  }

  /* ------------------------------------------------------------------------
     GitHub contributions
     ------------------------------------------------------------------------ */
  var contribLoading = document.getElementById("contrib-loading");
  var contribDetail = document.getElementById("contrib-detail");
  var contribGrid = document.getElementById("contrib-grid");
  var contribMonths = document.getElementById("contrib-months");
  var contribTotal = document.getElementById("contrib-total");
  var contribFallback = document.getElementById("contrib-fallback");

  function parseContributionCount(text) {
    var match = String(text || "").match(/([\d,]+)\s+contributions?/i);
    return match ? parseInt(match[1].replace(/,/g, ""), 10) || 0 : 0;
  }

  function parseContributionsHtml(html) {
    // GitHub's fragment contains inline styles that are irrelevant to parsing
    // and would trip the page's Content Security Policy inside DOMParser.
    var sanitized = String(html)
      .replace(/<style\b[^>]*>[\s\S]*?<\/style>/gi, "")
      .replace(/\sstyle\s*=\s*("[^"]*"|'[^']*')/gi, "");
    var doc = new DOMParser().parseFromString(sanitized, "text/html");
    var tooltips = {};

    Array.prototype.forEach.call(doc.querySelectorAll("tool-tip[for]"), function (tooltip) {
      tooltips[tooltip.getAttribute("for")] = tooltip.textContent;
    });

    var cells = Array.prototype.map.call(doc.querySelectorAll("td[data-date]"), function (node) {
      var date = node.getAttribute("data-date");
      var tooltip = tooltips[node.id] || "";
      var count = parseContributionCount(tooltip);
      var level = Math.max(0, Math.min(4, parseInt(node.getAttribute("data-level"), 10) || 0));
      return { date: date, count: count, level: level };
    });

    if (!cells.length) {
      throw new Error("No contribution data found");
    }

    cells.sort(function (a, b) {
      return a.date < b.date ? -1 : a.date > b.date ? 1 : 0;
    });

    var total = cells.reduce(function (sum, cell) {
      return sum + cell.count;
    }, 0);

    var heading = doc.querySelector("#js-contribution-activity-description");
    if (heading) {
      var headingText = heading.textContent.replace(/\s+/g, " ").trim();
      var headingMatch = headingText.match(/([\d,]+)\s+contributions?/i);
      if (headingMatch) {
        total = parseInt(headingMatch[1].replace(/,/g, ""), 10) || total;
      }
    }

    return {
      contributions: cells,
      total: { lastYear: total }
    };
  }

  function renderContributions(data) {
    var cells = data && Array.isArray(data.contributions) ? data.contributions : [];
    if (!cells.length) {
      throw new Error("No contribution data returned");
    }

    var cellFragment = document.createDocumentFragment();
    var monthFragment = document.createDocumentFragment();
    var previousMonth = -1;

    cells.forEach(function (cell, index) {
      var parts = String(cell.date || "").split("-").map(Number);
      var year = parts[0];
      var month = parts[1];
      var day = parts[2];
      var count = Number(cell.count) || 0;
      var level = Math.max(0, Math.min(4, Number(cell.level) || 0));

      var square = document.createElement("span");
      square.className = "contrib-cell level-" + level;
      var label = count + " contribution" + (count === 1 ? "" : "s") +
        " on " + MONTHS[month - 1] + " " + day + ", " + year;
      square.title = label;
      square.setAttribute("aria-label", label);
      cellFragment.appendChild(square);

      if (index % 7 === 0) {
        var monthLabel = document.createElement("span");
        monthLabel.className = "contrib-month";
        monthLabel.textContent = month - 1 !== previousMonth ? MONTHS[month - 1] : "";
        previousMonth = month - 1;
        monthFragment.appendChild(monthLabel);
      }
    });

    contribGrid.replaceChildren(cellFragment);
    contribMonths.replaceChildren(monthFragment);

    var total = data && data.total ? data.total.lastYear : null;
    contribTotal.textContent = typeof total === "number"
      ? total.toLocaleString() + " contribution" + (total === 1 ? "" : "s") + " in the last year"
      : "";

    var a11yLabel = typeof total === "number"
      ? "GitHub contribution graph: " + total + " contributions in the last year"
      : "GitHub contribution graph";
    contribGrid.setAttribute("aria-label", a11yLabel);

    contribLoading.hidden = true;
    contribFallback.hidden = true;
    contribDetail.hidden = false;
  }

  function showContribFallback() {
    contribLoading.hidden = true;
    contribDetail.hidden = true;
    contribFallback.hidden = false;
  }

  function loadContributions() {
    if (!contribGrid) return;

    try {
      var cached = JSON.parse(sessionStorage.getItem(CONTRIB_CACHE_KEY) || "null");
      if (cached && cached.data && Date.now() - cached.savedAt < CONTRIB_CACHE_TTL) {
        renderContributions(cached.data);
        return;
      }
    } catch (e) {
      /* ignore unreadable cache */
    }

    fetchText(CONTRIB_API_URL, 12000)
      .then(function (html) {
        var data = parseContributionsHtml(html);
        renderContributions(data);
        try {
          sessionStorage.setItem(CONTRIB_CACHE_KEY, JSON.stringify({ savedAt: Date.now(), data: data }));
        } catch (e) {
          /* storage may be unavailable; rendering already succeeded */
        }
      })
      .catch(function () {
        showContribFallback();
      });
  }

  loadContributions();

  /* ------------------------------------------------------------------------
     Live visitor counter
     ------------------------------------------------------------------------ */
  var visitorEl = document.getElementById("visitor-count");

  if (visitorEl) {
    fetchJson(VISITOR_API_URL, 8000)
      .then(function (data) {
        var count = Number(data && data.count);
        visitorEl.textContent = "visitors: " + (Number.isFinite(count) ? count.toLocaleString() : "—");
      })
      .catch(function () {
        visitorEl.textContent = "visitors: —";
      });
  }
})();
