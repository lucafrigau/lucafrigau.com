// Search and filters for the lists of publications ({{< pub-search >}},
// Publications page).
//
// The form is hidden in the HTML and shown by this script, so that without
// JavaScript the page simply shows the complete list. Filters: words in the
// title, authors or venue (all words must match, accents ignored), research
// line, type and a range of years. They combine; the number of results is
// announced to screen readers. If the years are reversed, the menu just
// changed keeps its year, the other one follows it and the announcement says
// the new range.
//
// The filters are kept in the fragment of the address
// (publications.html#search?q=...&line=...), so that a selection can be
// shared. The fragment never leaves the browser: it is not sent to the
// server, it is not part of the referrer of the next page, and the visit
// counter (GoatCounter, which sends location.search) does not see it.
//
// No libraries, no requests to other sites, no storage, no cookies.
(function () {
  "use strict";

  var form = document.querySelector("form.pub-search");
  if (!form) return;

  var query = form.querySelector("#pub-q");
  var lineSel = form.querySelector("#pub-line");
  var typeSel = form.querySelector("#pub-type");
  var fromSel = form.querySelector("#pub-from");
  var toSel = form.querySelector("#pub-to");
  var status = form.querySelector(".pub-search__status");
  var reset = form.querySelector(".pub-search__reset");

  function norm(s) {
    return (s || "").normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase();
  }

  // The sections searched, their entries and their year headings.
  var sections = [];
  var items = [];
  (form.getAttribute("data-sections") || "").split(",").forEach(function (id) {
    var section = document.getElementById(id.trim());
    if (!section) return;
    sections.push(section);
    section.querySelectorAll("li.pub[data-kind]").forEach(function (li) {
      var text = [".pub-title", ".pub-authors", ".pub-source", ".pub-note"].map(function (sel) {
        var el = li.querySelector(sel);
        return el ? el.textContent : "";
      }).join(" ");
      items.push({
        li: li,
        text: norm(text),
        kind: li.getAttribute("data-kind"),
        line: li.getAttribute("data-line") || "",
        year: parseInt(li.getAttribute("data-year"), 10) || 0
      });
    });
  });
  if (!items.length) return;

  function valid(select, value) {
    return Array.prototype.some.call(select.options, function (o) { return o.value === value; });
  }

  function isActive() {
    return Boolean(query.value.trim() || lineSel.value || typeSel.value || fromSel.value || toSel.value);
  }

  // Reversed years are put right in the menus too: the menu just changed
  // keeps its year and the other one follows it; reversed years given in the
  // address are swapped. The next announcement then says the new range, so
  // that the change of the other menu is not silent.
  var rangeNote = "";
  function fixRange(changed) {
    var from = parseInt(fromSel.value, 10);
    var to = parseInt(toSel.value, 10);
    if (!from || !to || from <= to) return;
    if (changed === fromSel) {
      toSel.value = fromSel.value;
    } else if (changed === toSel) {
      fromSel.value = toSel.value;
    } else {
      var v = fromSel.value;
      fromSel.value = toSel.value;
      toSel.value = v;
    }
    rangeNote = ", from " + fromSel.value + " to " + toSel.value;
  }

  // The filters in the address: #search?q=...&line=...
  var PREFIX = "#search?";
  function given() {
    var h = location.hash;
    return new URLSearchParams(h.indexOf(PREFIX) === 0 ? h.slice(PREFIX.length) : "");
  }

  var announce = null;

  function apply(fromTyping) {
    var words = norm(query.value).split(/\s+/).filter(Boolean);
    var from = parseInt(fromSel.value, 10) || 0;
    var to = parseInt(toSel.value, 10) || 9999;
    if (from > to) { var t = from; from = to; to = t; }
    var active = isActive();
    var shown = 0;

    items.forEach(function (it) {
      var ok = (!lineSel.value || it.line === lineSel.value)
        && (!typeSel.value || it.kind === typeSel.value)
        && it.year >= from && it.year <= to
        && words.every(function (w) { return it.text.indexOf(w) !== -1; });
      it.li.hidden = !ok;
      if (ok) shown += 1;
    });

    sections.forEach(function (section) {
      var any = false;
      section.querySelectorAll("h3.pub-year").forEach(function (heading) {
        var list = heading.nextElementSibling;
        var visible = Boolean(list && list.querySelector("li.pub:not([hidden])"));
        heading.hidden = !visible;
        if (list) list.hidden = !visible;
        any = any || visible;
      });
      section.hidden = active && !any;
      // A collapsed list (conference contributions) opens while a filter is
      // active, and goes back to how it was when the filters are cleared.
      section.querySelectorAll("details.pub-details").forEach(function (d) {
        if (active) {
          if (!d.hasAttribute("data-was-open")) d.setAttribute("data-was-open", d.open ? "1" : "0");
          d.open = true;
        } else if (d.hasAttribute("data-was-open")) {
          d.open = d.getAttribute("data-was-open") === "1";
          d.removeAttribute("data-was-open");
        }
      });
    });

    var text = active
      ? (shown === 0 ? "No publications match these filters."
        : "Showing " + shown + " of " + items.length + " publication" + (items.length === 1 ? "" : "s") + rangeNote + ".")
      : items.length + " publications.";
    rangeNote = "";
    // While typing, announce the number only when the typing pauses.
    clearTimeout(announce);
    if (fromTyping) {
      announce = setTimeout(function () { status.textContent = text; }, 400);
    } else {
      status.textContent = text;
    }

    var params = new URLSearchParams();
    if (query.value.trim()) params.set("q", query.value.trim());
    if (lineSel.value) params.set("line", lineSel.value);
    if (typeSel.value) params.set("type", typeSel.value);
    if (fromSel.value) params.set("from", fromSel.value);
    if (toSel.value) params.set("to", toSel.value);
    var search = params.toString();
    // Only the fragment changes; without filters, "#search?..." goes back to
    // "#search" and any other fragment is left as it is.
    var hash = search ? PREFIX + search
      : (location.hash.indexOf(PREFIX) === 0 ? "#search" : location.hash);
    if (hash !== location.hash) {
      try {
        history.replaceState(history.state, "", location.pathname + location.search + hash);
      } catch (e) { /* the address is only a convenience */ }
    }
  }

  // Filters given in the address of the page; values that are not in the
  // menus are ignored.
  function readAddress() {
    var start = given();
    query.value = start.get("q") || "";
    [[lineSel, "line"], [typeSel, "type"], [fromSel, "from"], [toSel, "to"]].forEach(function (pair) {
      var v = start.get(pair[1]) || "";
      pair[0].value = valid(pair[0], v) ? v : "";
    });
    fixRange(null);
  }

  // The browser cannot scroll to "#search?...": scroll to the section here.
  function showResults() {
    if (isActive() && location.hash.indexOf(PREFIX) === 0) {
      (document.getElementById("search") || form).scrollIntoView();
    }
  }

  readAddress();

  form.addEventListener("submit", function (e) { e.preventDefault(); apply(false); });
  query.addEventListener("input", function () { apply(true); });
  [lineSel, typeSel, fromSel, toSel].forEach(function (s) {
    s.addEventListener("change", function () { fixRange(s); apply(false); });
  });
  reset.addEventListener("click", function () {
    query.value = "";
    lineSel.value = typeSel.value = fromSel.value = toSel.value = "";
    apply(false);
    query.focus();
  });

  var fallback = document.querySelector(".pub-search__fallback");
  if (fallback) fallback.remove();
  form.hidden = false;
  apply(false);
  showResults();

  // Another selection put in the address of the open page (for example a
  // shared link pasted in the same tab) is applied without reloading.
  window.addEventListener("hashchange", function () {
    if (location.hash.indexOf(PREFIX) !== 0) return;
    readAddress();
    apply(false);
    showResults();
  });
})();
