/**
 * Homega Landing Page — Main JS
 * Plain vanilla JS, no dependencies.
 *
 * Features:
 * 1. Site header — scroll shadow + mobile menu toggle
 * 2. FAQ accordion (single-open behavior using <details>)
 * 3. Sticky mobile CTA (Intersection Observer)
 * 4. Scroll-triggered entrance animations (Intersection Observer)
 * 5. Language switcher (handled via footer links — no JS needed)
 */

(function () {
  'use strict';

  /* -----------------------------------------------------------------
     1. Site Header — scroll shadow + mobile menu
     ----------------------------------------------------------------- */
  var header = document.querySelector('.site-header');
  var menuToggle = document.querySelector('.site-header__menu-toggle');
  var mobileMenu = document.querySelector('.site-header__mobile-menu');

  // Add shadow on scroll
  if (header) {
    window.addEventListener('scroll', function () {
      if (window.scrollY > 10) {
        header.classList.add('site-header--scrolled');
      } else {
        header.classList.remove('site-header--scrolled');
      }
    }, { passive: true });
  }

  // Mobile menu toggle
  if (menuToggle && mobileMenu) {
    function toggleMenu() {
      var isOpen = mobileMenu.classList.toggle('is-open');
      menuToggle.setAttribute('aria-expanded', isOpen ? 'true' : 'false');
      mobileMenu.setAttribute('aria-hidden', isOpen ? 'false' : 'true');
    }

    menuToggle.addEventListener('click', toggleMenu);

    // iOS Safari: sticky headers can swallow click events — touchend as fallback
    var touchMoved = false;
    menuToggle.addEventListener('touchstart', function () { touchMoved = false; }, { passive: true });
    menuToggle.addEventListener('touchmove', function () { touchMoved = true; }, { passive: true });
    menuToggle.addEventListener('touchend', function (e) {
      if (!touchMoved) {
        e.preventDefault(); // prevent duplicate click
        toggleMenu();
      }
    });

    // Close menu when a link is clicked
    mobileMenu.querySelectorAll('a').forEach(function (link) {
      link.addEventListener('click', function () {
        mobileMenu.classList.remove('is-open');
        menuToggle.setAttribute('aria-expanded', 'false');
        mobileMenu.setAttribute('aria-hidden', 'true');
      });
    });
  }

  /* -----------------------------------------------------------------
     2. FAQ Accordion — Single-open behavior
     When one <details> opens, close all others in the same list.
     ----------------------------------------------------------------- */
  var faqList = document.querySelector('.faq__list');
  if (faqList) {
    faqList.addEventListener('toggle', function (e) {
      if (!e.target.open) return;
      var items = faqList.querySelectorAll('details');
      items.forEach(function (item) {
        if (item !== e.target && item.open) {
          item.open = false;
        }
      });
    }, true);
  }

  /* -----------------------------------------------------------------
     2. Scroll-triggered entrance animations
     Elements with .animate-on-scroll fade in when they enter viewport.
     ----------------------------------------------------------------- */
  var animEls = document.querySelectorAll('.animate-on-scroll');
  if ('IntersectionObserver' in window && animEls.length) {
    var animObs = new IntersectionObserver(function (entries) {
      entries.forEach(function (entry) {
        if (entry.isIntersecting) {
          entry.target.classList.add('is-visible');
          animObs.unobserve(entry.target);
        }
      });
    }, { threshold: 0.1 });
    animEls.forEach(function (el) { animObs.observe(el); });
  }

  /* -----------------------------------------------------------------
     3. Testimonials Carousel
     Infinite-loop auto-scrolling carousel with prev/next and dots.
     ----------------------------------------------------------------- */
  var carousel = document.getElementById('testimonials-carousel');
  var prevBtn = document.getElementById('testimonials-prev');
  var nextBtn = document.getElementById('testimonials-next');
  var dotsContainer = document.getElementById('testimonials-dots');

  if (carousel && prevBtn && nextBtn && dotsContainer) {
    var originalCards = Array.from(carousel.querySelectorAll('.testimonial-card'));
    var totalOriginal = originalCards.length;
    var currentIndex = 0;
    var autoplayInterval;
    var autoplayDelay = 2500;

    // Clone all cards and append for infinite loop
    originalCards.forEach(function (card) {
      var clone = card.cloneNode(true);
      clone.classList.add('is-clone');
      clone.setAttribute('aria-hidden', 'true');
      Array.prototype.forEach.call(clone.querySelectorAll('video'), function (v) { v.preload = 'none'; });
      carousel.appendChild(clone);
    });

    var allCards = carousel.querySelectorAll('.testimonial-card');

    // Create dots (only for original cards)
    originalCards.forEach(function (_, i) {
      var dot = document.createElement('button');
      dot.className = 'testimonials__dot' + (i === 0 ? ' is-active' : '');
      dot.setAttribute('aria-label', '第' + (i + 1) + '個用家分享');
      dot.addEventListener('click', function () {
        scrollToCard(i);
        resetAutoplay();
      });
      dotsContainer.appendChild(dot);
    });

    function updateDots(index) {
      var mapped = index % totalOriginal;
      var dots = dotsContainer.querySelectorAll('.testimonials__dot');
      dots.forEach(function (d, i) {
        d.classList.toggle('is-active', i === mapped);
      });
    }

    function scrollToCard(index) {
      var cards = Array.from(allCards);
      if (index < 0 || index >= cards.length) return;
      var card = cards[index];
      carousel.scrollTo({ left: card.offsetLeft - carousel.offsetLeft, behavior: 'smooth' });
      currentIndex = index;
      updateDots(index);
    }

    // When scroll reaches cloned section, silently jump back to original
    function handleInfiniteLoop() {
      var cards = Array.from(allCards);
      var firstClone = cards[totalOriginal];
      if (!firstClone) return;
      var cloneStart = firstClone.offsetLeft - carousel.offsetLeft;
      if (carousel.scrollLeft >= cloneStart - 10) {
        carousel.style.scrollBehavior = 'auto';
        carousel.scrollLeft = 0;
        currentIndex = 0;
        updateDots(0);
        // Restore smooth after the jump
        requestAnimationFrame(function () {
          carousel.style.scrollBehavior = '';
        });
      }
    }

    prevBtn.addEventListener('click', function () {
      if (currentIndex <= 0) {
        scrollToCard(totalOriginal - 1);
      } else {
        scrollToCard(currentIndex - 1);
      }
      resetAutoplay();
    });

    nextBtn.addEventListener('click', function () {
      scrollToCard(currentIndex + 1);
      resetAutoplay();
    });

    // Update dots on manual scroll/swipe
    var scrollTimer;
    carousel.addEventListener('scroll', function () {
      clearTimeout(scrollTimer);
      scrollTimer = setTimeout(function () {
        handleInfiniteLoop();
        var scrollLeft = carousel.scrollLeft;
        var closestIndex = 0;
        var closestDist = Infinity;
        Array.from(allCards).forEach(function (card, i) {
          var dist = Math.abs(card.offsetLeft - carousel.offsetLeft - scrollLeft);
          if (dist < closestDist) {
            closestDist = dist;
            closestIndex = i;
          }
        });
        currentIndex = closestIndex;
        updateDots(closestIndex);
      }, 100);
    }, { passive: true });

    // Autoplay — never while a video slide is playing, or it scrolls away mid-sentence
    var videoPlaying = false;
    carousel.addEventListener('play', function () { videoPlaying = true; clearInterval(autoplayInterval); }, true);
    carousel.addEventListener('pause', function () { videoPlaying = false; resetAutoplay(); }, true);
    carousel.addEventListener('ended', function () { videoPlaying = false; resetAutoplay(); }, true);

    function startAutoplay() {
      clearInterval(autoplayInterval);
      if (videoPlaying) return;
      autoplayInterval = setInterval(function () {
        scrollToCard(currentIndex + 1);
      }, autoplayDelay);
    }

    function resetAutoplay() {
      clearInterval(autoplayInterval);
      startAutoplay();
    }

    startAutoplay();

    // Pause on hover/touch
    carousel.addEventListener('mouseenter', function () { clearInterval(autoplayInterval); });
    carousel.addEventListener('mouseleave', function () { startAutoplay(); });
    carousel.addEventListener('touchstart', function () { clearInterval(autoplayInterval); }, { passive: true });
    carousel.addEventListener('touchend', function () { resetAutoplay(); }, { passive: true });
  }

  /* -----------------------------------------------------------------
     4. Sticky mobile CTA
     Show when hero CTA button scrolls out of viewport.
     Hidden on tablet+ via CSS (display: none !important above 768px).
     ----------------------------------------------------------------- */
  var heroCta = document.querySelector('.hero__cta');
  var stickyCta = document.getElementById('sticky-mobile-cta');
  if (heroCta && stickyCta && 'IntersectionObserver' in window) {
    var stickyObs = new IntersectionObserver(function (entries) {
      entries.forEach(function (entry) {
        if (entry.isIntersecting) {
          stickyCta.setAttribute('aria-hidden', 'true');
          stickyCta.style.display = 'none';
          document.body.style.paddingBottom = '0';
        } else {
          stickyCta.setAttribute('aria-hidden', 'false');
          stickyCta.style.display = 'flex';
          document.body.style.paddingBottom = '68px';
        }
      });
    }, { threshold: 0 });
    stickyObs.observe(heroCta);
  }

  /* -----------------------------------------------------------------
     5. Checkout links → store: ad tags + click events
     Buy buttons carry data-checkout (e.g. "3box"), data-value (HKD)
     and data-product. Purchases happen on store.tigroxglobal.com, so the
     click is the last step these pages can see; the ad tags are copied
     onto the store link so the store can attribute the order.
     Tags are kept for the browser tab session, so a visitor who lands on
     one page and buys from another still carries them.
     ----------------------------------------------------------------- */
  // A/B test version of /promo/hmg/ (nginx serves a or b at one URL; the page says which
  // in <meta name="hmg-variant">). Pages without that meta (the brand site) get '' and
  // every line below behaves exactly as it did before the test.
  var hmgMeta = document.querySelector('meta[name="hmg-variant"]');
  var hmgVariant = hmgMeta && /^[ab]$/.test(hmgMeta.getAttribute('content')) ? hmgMeta.getAttribute('content') : '';

  // Offer switch: nginx adds data-offer="<promo id>" to <html> while a promo runs (nginx-offers.conf;
  // css/<id>.css shows the promo's prices from it, e.g. css/d11.css for 雙11). Here it only sets the
  // tracked basket value (data-<id>-value on a pack link becomes its data-value) and tags the
  // measurements price_mode <id>, or normal when no promo runs.
  var priceMode = document.documentElement.getAttribute('data-offer') || 'normal';
  // ids are lowercase letters and digits (tools/offers.py); checking that first keeps a stray value
  // from breaking the selector, which would stop the checkout tagging below
  if (priceMode !== 'normal' && /^[a-z][a-z0-9]*$/.test(priceMode)) {
    Array.prototype.forEach.call(document.querySelectorAll('[data-' + priceMode + '-value]'), function (el) {
      el.setAttribute('data-value', el.getAttribute('data-' + priceMode + '-value'));
    });
  }
  if (typeof window.clarity === 'function') window.clarity('set', 'price_mode', priceMode);

  var TAG_KEYS = ['utm_source', 'utm_medium', 'utm_campaign', 'utm_content', 'utm_term', 'fbclid'];
  var adTags = {};
  var incoming = new URLSearchParams(window.location.search);
  TAG_KEYS.forEach(function (k) { if (incoming.get(k)) adTags[k] = incoming.get(k); });
  try {
    if (Object.keys(adTags).length) {
      sessionStorage.setItem('tigrox_ad_tags', JSON.stringify(adTags));
    } else {
      adTags = JSON.parse(sessionStorage.getItem('tigrox_ad_tags') || '{}') || {};
    }
  } catch (e) { /* storage blocked: tags from this page's URL still apply */ }

  var checkoutLinks = document.querySelectorAll('a[data-checkout]');
  Array.prototype.forEach.call(checkoutLinks, function (a) {
    try {
      var url = new URL(a.href);
      Object.keys(adTags).forEach(function (k) {
        if (!url.searchParams.has(k)) url.searchParams.set(k, adTags[k]);
      });
      // The store records utm_medium on each order: paid_a / paid_b (direct_a when no
      // tag came in) count the orders per version. The other tags stay as they came.
      if (hmgVariant) url.searchParams.set('utm_medium', (adTags.utm_medium || 'direct') + '_' + hmgVariant);
      a.href = url.toString();
    } catch (e) { /* leave the link untouched */ }

    a.addEventListener('click', function () {
      var product = a.getAttribute('data-product') || 'Homega';
      var variant = a.getAttribute('data-checkout');
      var value = Number(a.getAttribute('data-value')) || 0;
      // data-cta names the button on pages with several of them (hero, chart, sticky...),
      // so the reports can tell which one led to the store. Pages without it send
      // exactly what they always did: no cta key at all, not an empty one.
      var cta = a.getAttribute('data-cta');
      // The Wellous store now loads this same pixel and reports its own InitiateCheckout
      // (and Purchase) once the checkout opens, so this tap goes out under a custom name.
      // Sending InitiateCheckout from here too would count every checkout twice.
      if (window.fbq) {
        var fbData = { content_name: product + ' ' + variant, currency: 'HKD', value: value };
        if (cta) fbData.cta = cta;
        if (hmgVariant) fbData.variant = hmgVariant;
        fbData.price_mode = priceMode;
        window.fbq('trackCustom', 'BuyTap', fbData);
      }
      if (window.gtag) {
        var gaParams = {
          currency: 'HKD', value: value,
          items: [{ item_name: product, item_variant: variant }]
        };
        if (cta) gaParams.cta = cta;
        if (hmgVariant) gaParams.hmg_variant = hmgVariant;
        gaParams.price_mode = priceMode;
        window.gtag('event', 'begin_checkout', gaParams);
      }
      // Microsoft Clarity's tag (on every marketing page) defines window.clarity; pages
      // without it skip this.
      if (cta && typeof window.clarity === 'function') {
        window.clarity('event', 'buy_' + cta);
      }
    });
  });

  /* -----------------------------------------------------------------
     6. A/B test (/promo/hmg/ only, hmgVariant set): the version goes to Clarity
     once, and a few engagement events go to GA4 and Clarity under the same
     names on both versions. GA4 also has the version on every event through
     the page's gtag('config', …, { hmg_variant }) in <head>.
     ----------------------------------------------------------------- */
  if (hmgVariant) {
    if (typeof window.clarity === 'function') window.clarity('set', 'hmg_variant', hmgVariant);

    var hmgEvent = function (name, params) {
      params.hmg_variant = hmgVariant;
      if (window.gtag) window.gtag('event', name, params);
      if (typeof window.clarity === 'function') window.clarity('event', name);
    };

    // <details> fire toggle (it does not bubble, so listen while it travels down)
    document.addEventListener('toggle', function (e) {
      var d = e.target;
      if (!d || !d.open || !d.classList) return;
      if (d.classList.contains('faq__item')) {
        var q = d.querySelector('summary');
        hmgEvent('faq_open', { faq: (q ? q.textContent : '').trim().slice(0, 30) });
      } else if (d.classList.contains('bmore')) {
        hmgEvent('more_open', { block: d.getAttribute('data-more') || '' });
      }
    }, true);

    // the SGS / IFOS report viewer opens from these links
    Array.prototype.forEach.call(document.querySelectorAll('a[data-report]'), function (a) {
      a.addEventListener('click', function () {
        var file = (a.getAttribute('href') || '').split('?')[0].split('/').pop();
        hmgEvent('report_open', { report: a.id || file });
      });
    });

    // the two expert videos: the first play of each
    Array.prototype.forEach.call(document.querySelectorAll('video'), function (v) {
      var src = v.querySelector('source');
      var file = (src ? src.getAttribute('src') : v.getAttribute('src')) || '';
      var name = /arlene/.test(file) ? 'arlene' : /dr-alan/.test(file) ? 'dr-alan' : '';
      if (!name) return;
      var played = false;
      v.addEventListener('play', function () {
        if (played) return;
        played = true;
        hmgEvent('video_play', { video: name });
      });
    });
  }
})();
