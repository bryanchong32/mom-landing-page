/* Test-only page probe (tools/check-switch.sh injects it into the TEST image's pages; never in
   the repo's pages). After load it records what a visitor sees and what the trackers get, then
   writes it as JSON into a pre element (id probe), which headless Chrome's --dump-dom prints. The real
   GA4 / Meta / Clarity scripts are blocked by the check, so their inline stubs keep every call. */
(function () {
  function visibleText(el) { return el ? el.innerText.replace(/\s+/g, ' ').trim() : null; }
  function shown(sel) {
    var el = document.querySelector(sel);
    return !!el && getComputedStyle(el).display !== 'none';
  }
  function args(a) { return Array.prototype.slice.call(a); }
  window.addEventListener('load', function () {
    setTimeout(function () {
      var out = { offer: document.documentElement.getAttribute('data-offer') };
      var dl = (window.dataLayer || []).map(args);
      var cfg = dl.filter(function (a) { return a[0] === 'config'; })[0];
      out.config = cfg ? cfg[2] : null;
      out.strips = { d11: shown('.d11-coupon'), zz9: shown('.zz9-strip'), d11bar: shown('.d11-bar') };
      out.plans = Array.prototype.map.call(document.querySelectorAll('.picker .plan__cost b, .pricing-card__amount'),
        function (b) { return visibleText(b); });
      var buy = document.querySelector('a[data-buy]') || document.querySelector('a[data-checkout="3box"]');
      out.buy = { text: visibleText(buy), value: buy && buy.getAttribute('data-value') };
      out.sticky = visibleText(document.querySelector('[data-sticky-price]'));
      var r6 = document.querySelector('[data-plans] input[value="6"]');
      if (r6) {
        r6.checked = true;
        r6.dispatchEvent(new Event('change', { bubbles: true }));
        out.buy6 = { text: visibleText(buy), value: buy.getAttribute('data-value') };
        out.sticky6 = visibleText(document.querySelector('[data-sticky-price]'));
      }
      var six = document.querySelector('a[data-checkout="6box"]:not([data-buy])');
      if (six) out.six = { text: visibleText(six), value: six.getAttribute('data-value') };
      // the probe's own tap stays on this page (main.js's click handler still runs); only this one
      // tap is held back, so the page answers real taps as usual afterwards
      function hold(e) { e.preventDefault(); }
      document.addEventListener('click', hold, true);
      if (buy) buy.click();
      document.removeEventListener('click', hold, true);
      var ga = (window.dataLayer || []).map(args).filter(function (a) { return a[1] === 'begin_checkout'; }).pop();
      out.ga = ga ? { value: ga[2].value, price_mode: ga[2].price_mode, hmg_variant: ga[2].hmg_variant } : null;
      var fb = ((window.fbq && window.fbq.queue) || []).map(args).filter(function (a) { return a[0] === 'trackCustom'; }).pop();
      out.fb = fb ? { value: fb[2].value, price_mode: fb[2].price_mode, variant: fb[2].variant } : null;
      var cl = ((window.clarity && window.clarity.q) || []).map(args).filter(function (a) { return a[0] === 'set' && a[1] === 'price_mode'; }).pop();
      out.clarity = cl ? cl[2] : null;
      var pre = document.createElement('pre');
      pre.id = 'probe';
      pre.textContent = JSON.stringify(out);
      document.body.appendChild(pre);
    }, 400);
  });
})();
