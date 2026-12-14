// Co-author network ({{< coauthor-network >}}, Publications page): under the
// pointer, a circle, the people linked to it and their lines stay in full
// colour and the rest fades. On narrow screens, where the drawing scrolls
// sideways, it starts at the circle of the person with most joint
// publications rather than at the left edge. Without this script the figure
// is the same, without the highlighting; each circle keeps its tooltip.
//
// No libraries, no requests to other sites, no storage, no cookies.
(function () {
  "use strict";

  document.querySelectorAll("svg.coauthor-net").forEach(function (svg) {
    var scroller = svg.parentNode;
    var first = svg.querySelector('.cn-node[data-i="1"] .cn-dot');
    if (first && scroller.classList.contains("chart-scroll") && scroller.scrollWidth > scroller.clientWidth) {
      var x = first.cx.baseVal.value / svg.viewBox.baseVal.width * svg.getBoundingClientRect().width;
      scroller.scrollLeft = Math.max(0, x - scroller.clientWidth / 2);
    }

    var links = {};
    svg.querySelectorAll(".cn-link").forEach(function (line) {
      [line.getAttribute("data-a"), line.getAttribute("data-b")].forEach(function (i) {
        (links[i] = links[i] || []).push(line);
      });
    });

    // The circle and the name of a person.
    function parts(i) {
      return svg.querySelectorAll('.cn-node[data-i="' + i + '"], .cn-label[data-i="' + i + '"]');
    }

    function clear() {
      svg.classList.remove("is-focus");
      svg.querySelectorAll(".is-on").forEach(function (el) {
        el.classList.remove("is-on");
      });
    }

    function show(i) {
      clear();
      svg.classList.add("is-focus");
      parts(i).forEach(function (el) {
        el.classList.add("is-on");
      });
      (links[i] || []).forEach(function (line) {
        var a = line.getAttribute("data-a");
        line.classList.add("is-on");
        parts(a === i ? line.getAttribute("data-b") : a).forEach(function (el) {
          el.classList.add("is-on");
        });
      });
    }

    svg.querySelectorAll(".cn-node").forEach(function (node) {
      node.addEventListener("mouseenter", function () {
        show(node.getAttribute("data-i"));
      });
      node.addEventListener("mouseleave", clear);
    });
  });
})();
