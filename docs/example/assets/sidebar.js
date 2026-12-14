// Copyright 2026 Petr Mukhachev | SPDX-License-Identifier: MIT
//
// Resizing the sidebar (SB-5): dragging the .sidebar-resize strip changes the
// sidebar's width for the page; the width is remembered in the browser and
// applied on every page of the site. The sidebar tree's collapsible branches
// (SB-6): a branch's open state is remembered the same way, the user's own
// choice overriding the server default (the current page's path open) on
// every page of the site. Hiding the sidebar (SB-9): a button on the sidebar
// hides it, a button at the page's left edge shows it again, and the choice
// is remembered the same way. Progressive enhancement like the table
// sorting (SB-4): a page whose script does not run keeps the default width
// and the server's open branches, and the strip, inert, changes nothing.
(function () {
  "use strict";

  var MIN = 160, MAX = 640, STEP = 16; // px; keyboard steps, Shift for four
  var KEY = "sysml-publish:sidebar-width";
  var TREE_KEY = "sysml-publish:sidebar-open";
  var HIDDEN_KEY = "sysml-publish:sidebar-hidden";

  var root = document.documentElement;
  var handle = document.querySelector(".sidebar-resize");
  var sidebar = document.querySelector(".sidebar");
  var nav = sidebar && sidebar.querySelector("nav");
  if (!handle || !sidebar) return;

  // Hiding (SB-9): the class on the root, remembered across the site's
  // pages the width and the branches are. The hide button sits on the
  // sidebar; the show button, at the page's left edge, is the layout's
  // to reveal — the class is the whole difference.
  var hideButton = document.querySelector(".sidebar-hide");
  var showButton = document.querySelector(".sidebar-show");
  function setHidden(hidden) {
    root.classList.toggle("sidebar-hidden", hidden);
    if (hideButton) hideButton.hidden = hidden;
    if (showButton) showButton.hidden = !hidden;
    try { localStorage.setItem(HIDDEN_KEY, hidden ? "1" : "0"); } catch (e) {}
  }
  var savedHidden = false;
  try { savedHidden = localStorage.getItem(HIDDEN_KEY) === "1"; } catch (e) {}
  if (savedHidden) setHidden(true);
  if (hideButton) hideButton.addEventListener("click", function () { setHidden(true); });
  if (showButton) showButton.addEventListener("click", function () { setHidden(false); });

  function clamp(px) {
    return Math.min(MAX, Math.max(MIN, px));
  }

  function setWidth(px) {
    root.style.setProperty("--sidebar-width", px + "px");
  }

  function store() {
    try { localStorage.setItem(KEY, String(width)); } catch (e) {}
  }

  function forget() {
    try { localStorage.removeItem(KEY); } catch (e) {}
  }

  // The default is the width the stylesheet gives before any change.
  var def = sidebar.getBoundingClientRect().width;

  // Restore the width the user chose on an earlier page of this site.
  var saved = NaN;
  try { saved = parseFloat(localStorage.getItem(KEY)); } catch (e) {}
  if (!isNaN(saved)) setWidth(clamp(saved));

  var width = clamp(isNaN(saved) ? def : saved);

  // Dragging: from the strip, the width follows the pointer until release.
  var startX = null, startW = 0;
  handle.addEventListener("pointerdown", function (e) {
    if (e.pointerType === "mouse" && e.button !== 0) return;
    handle.setPointerCapture(e.pointerId);
    startX = e.clientX;
    startW = width;
    root.classList.add("sidebar-resizing");
    e.preventDefault();
  });
  handle.addEventListener("pointermove", function (e) {
    if (startX === null) return;
    width = clamp(startW + e.clientX - startX);
    setWidth(width);
  });
  function endDrag() {
    if (startX === null) return;
    startX = null;
    root.classList.remove("sidebar-resizing");
    store();
  }
  handle.addEventListener("pointerup", endDrag);
  handle.addEventListener("pointercancel", endDrag);

  // Double-click restores the stylesheet's default.
  handle.addEventListener("dblclick", function () {
    root.style.removeProperty("--sidebar-width");
    width = def;
    forget();
  });

  // Keyboard: the strip is a separator; the arrows widen and narrow it.
  handle.addEventListener("keydown", function (e) {
    var d = e.shiftKey ? 4 * STEP : STEP;
    if (e.key === "ArrowLeft") width = clamp(width - d);
    else if (e.key === "ArrowRight") width = clamp(width + d);
    else return;
    setWidth(width);
    store();
    e.preventDefault();
  });

  // The collapsible branches (SB-6). The user's choices are a sparse map by
  // branch; a branch the user never toggled keeps the server default, open
  // when it holds the current page's path. A browser that keeps nothing
  // keeps the defaults.
  if (!nav) return;
  var saved = {};
  try {
    var raw = JSON.parse(localStorage.getItem(TREE_KEY));
    if (raw && typeof raw === "object") saved = raw;
  } catch (e) {}

  var branches = nav.querySelectorAll("details[data-branch]");
  for (var i = 0; i < branches.length; i++) {
    var key = branches[i].getAttribute("data-branch");
    if (key in saved) branches[i].open = !!saved[key];
  }

  // The toggle event does not bubble; the capture listener sees it anyway.
  // Setting open in the restore above fires toggle too, writing back what
  // was just read — harmless.
  nav.addEventListener("toggle", function (e) {
    var d = e.target;
    if (!(d instanceof HTMLDetailsElement) || !d.hasAttribute("data-branch")) return;
    saved[d.getAttribute("data-branch")] = d.open;
    try { localStorage.setItem(TREE_KEY, JSON.stringify(saved)); } catch (err) {}
  }, true);
})();
