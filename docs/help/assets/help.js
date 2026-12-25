/* HIVE's Harness static help: local TOC filter + active-section highlighting.
   No network requests, no dependencies, no cookies, no storage. */
(function () {
  "use strict";

  var root = document.documentElement;
  root.classList.add("js");

  var zh = (root.lang || "").toLowerCase().indexOf("zh") === 0;
  var search = document.querySelector("[data-toc-search]");
  var status = document.querySelector("[data-toc-status]");
  var desktopLinks = Array.prototype.slice.call(document.querySelectorAll(".sidebar .toc-link"));
  var allLinks = Array.prototype.slice.call(document.querySelectorAll(".toc-link"));
  var groups = Array.prototype.slice.call(document.querySelectorAll(".sidebar .toc-group"));

  function normalize(value) {
    return (value || "").toLowerCase().replace(/\s+/g, " ").trim();
  }

  function linkHaystack(link) {
    var group = link.closest(".toc-group");
    var groupTitle = group ? group.querySelector(".toc-group-title") : null;
    return normalize(link.textContent + " " + (groupTitle ? groupTitle.textContent : ""));
  }

  function filterToc() {
    if (!search) return;
    var query = normalize(search.value);
    var shown = 0;
    desktopLinks.forEach(function (link) {
      var matches = !query || linkHaystack(link).indexOf(query) !== -1;
      link.hidden = !matches;
      if (matches) shown += 1;
    });
    groups.forEach(function (group) {
      var any = group.querySelector(".toc-link:not([hidden])");
      group.hidden = !any;
    });
    if (!status) return;
    if (!query) {
      status.textContent = zh ? "共 " + desktopLinks.length + " 个章节" : desktopLinks.length + " sections";
    } else if (shown === 0) {
      status.textContent = zh ? "没有匹配的章节" : "No matching sections";
    } else {
      status.textContent = zh
        ? "显示 " + shown + " / " + desktopLinks.length + " 个章节"
        : shown + " of " + desktopLinks.length + " sections";
    }
  }

  if (search) {
    search.addEventListener("input", filterToc);
    search.addEventListener("keydown", function (event) {
      if (event.key === "Escape" && search.value) {
        search.value = "";
        filterToc();
        event.preventDefault();
      }
    });
    filterToc();
  }

  document.addEventListener("keydown", function (event) {
    if (event.key !== "/" || event.metaKey || event.ctrlKey || event.altKey) return;
    var target = event.target;
    var tag = target && target.tagName ? target.tagName.toLowerCase() : "";
    if (tag === "input" || tag === "textarea" || tag === "select" || (target && target.isContentEditable)) return;
    if (!search) return;
    event.preventDefault();
    search.focus();
    search.select();
  });

  // Native <details> is the mobile TOC. Collapse it before navigating so the
  // destination is not displaced by the collapsed panel's height.
  Array.prototype.forEach.call(document.querySelectorAll(".mobile-toc .toc-link"), function (link) {
    link.addEventListener("click", function (event) {
      var details = link.closest(".mobile-toc");
      if (!details || !details.open) return;
      var id = (link.getAttribute("href") || "").replace(/^#/, "");
      if (!id || !document.getElementById(id)) return;
      event.preventDefault();
      details.open = false;
      if (typeof history.pushState === "function") {
        history.pushState(null, "", "#" + id);
      } else {
        window.location.hash = id;
      }
      var target = document.getElementById(id);
      if (!target) return;
      var reduce = window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches;
      target.scrollIntoView({ behavior: reduce ? "auto" : "smooth", block: "start" });
      var heading = target.querySelector("h2");
      if (heading) {
        heading.setAttribute("tabindex", "-1");
        heading.focus({ preventScroll: true });
      }
    });
  });

  // Active section highlighting. Falls back gracefully when JS or rAF is unavailable.
  var sections = Array.prototype.slice.call(document.querySelectorAll("main .doc-section"));
  if (!sections.length || !allLinks.length) return;

  var byId = {};
  allLinks.forEach(function (link) {
    var id = (link.getAttribute("href") || "").replace(/^#/, "");
    if (id && !byId[id]) byId[id] = [];
    if (id) byId[id].push(link);
  });

  var currentId = "";

  function setActive(id) {
    if (!id || id === currentId) return;
    currentId = id;
    allLinks.forEach(function (link) {
      var isActive = (link.getAttribute("href") || "") === "#" + id;
      link.classList.toggle("is-active", isActive);
      if (isActive) {
        link.setAttribute("aria-current", "location");
      } else {
        link.removeAttribute("aria-current");
      }
    });
  }

  function updateActive() {
    var probe = window.scrollY + Math.min(window.innerHeight * 0.3, 240) + 84;
    var id = sections[0].id;
    for (var i = 0; i < sections.length; i += 1) {
      if (sections[i].offsetTop <= probe) id = sections[i].id;
      else break;
    }
    var atBottom = window.innerHeight + window.scrollY >= document.documentElement.scrollHeight - 8;
    if (atBottom) id = sections[sections.length - 1].id;
    setActive(id);
  }

  var ticking = false;
  function onScroll() {
    if (ticking) return;
    ticking = true;
    if (typeof window.requestAnimationFrame === "function") {
      window.requestAnimationFrame(function () {
        ticking = false;
        updateActive();
      });
    } else {
      ticking = false;
      updateActive();
    }
  }

  window.addEventListener("scroll", onScroll, { passive: true });
  window.addEventListener("resize", onScroll);
  window.addEventListener("hashchange", onScroll);
  updateActive();
})();

/* Deep links from the macOS app: Safari may strip a file:// URL fragment on
   NSWorkspace.open, so the app opens `index.html?anchor=<id>` instead. This
   small handler scrolls to the same section id (used by the `?` buttons). */
(function () {
  function anchorFromQuery() {
    var anchor = null;
    try { anchor = new URLSearchParams(window.location.search).get("anchor"); } catch (e) {}
    if (!anchor) return;
    var target = document.getElementById(anchor);
    if (!target) return;
    function jump() {
      try {
        var reduce = window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches;
        target.scrollIntoView({ behavior: reduce ? "auto" : "auto", block: "start" });
        var tocLink = document.querySelector('.toc a[href="#' + anchor + '"]');
        if (tocLink) tocLink.setAttribute("aria-current", "true");
      } catch (e) {}
    }
    // Give the layout a tick (hero/images) before scrolling.
    if (document.readyState === "complete") { setTimeout(jump, 40); }
    else { window.addEventListener("load", function () { setTimeout(jump, 40); }); }
  }
  if (document.readyState === "loading") { document.addEventListener("DOMContentLoaded", anchorFromQuery); }
  else { anchorFromQuery(); }
})();
