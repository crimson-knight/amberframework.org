// The Push to start part of the front page. Without this script the page shows
// the open shop, every picture and every command.
{
  const part = document.getElementById('start');
  const shop = part.querySelector('[data-start-shop]');
  const stage = shop.querySelector('.stage9');
  const prefersStillPictures = matchMedia('(prefers-reduced-motion: reduce)').matches;
  const scrollBehavior = prefersStillPictures ? 'auto' : 'smooth';

  const fetchFilm = (address) => fetch(address).then((response) => (
    response.ok ? response.blob() : Promise.reject(new Error(`${address} answered ${response.status}`))
  ));

  // Plays a film once over *frame*. A fresh address each time makes an animated
  // picture start from its first drawing. `started` runs when it is on screen,
  // `finished` when it is gone, also after a film that could not be shown.
  const playFilm = (film, { place, lastsMilliseconds, started, finished }) => {
    const address = URL.createObjectURL(film);
    const picture = new Image();
    const end = () => {
      picture.remove();
      URL.revokeObjectURL(address);
      finished();
    };
    picture.className = 'mv';
    picture.alt = '';
    picture.onerror = end;
    picture.onload = () => {
      place(picture);
      started();
      setTimeout(() => picture.classList.add('bye'), lastsMilliseconds);
      setTimeout(end, lastsMilliseconds + 400);
    };
    picture.src = address;
  };

  const animateTiles = () => {
    const tiles = [...part.querySelectorAll('.dash li')].map((element) => ({
      element, frame: element.querySelector('.pic'), film: null, isPlaying: false,
    }));
    const tileOf = new Map(tiles.map((tile) => [tile.element, tile]));

    const loadFilm = (tile) => {
      tile.film ??= fetchFilm(tile.frame.dataset.film).catch(() => {
        tile.film = null;
        return null;
      });
      return tile.film;
    };

    const play = async (tile) => {
      if (tile.isPlaying) return;
      tile.isPlaying = true;
      const showLastPicture = () => tile.frame.classList.remove('wait');
      const finished = () => {
        showLastPicture();
        tile.isPlaying = false;
      };
      const film = await loadFilm(tile);
      if (!film) return finished();
      playFilm(film, {
        place: (picture) => tile.frame.append(picture),
        lastsMilliseconds: 4050,
        started: () => setTimeout(showLastPicture, 300),
        finished,
      });
    };

    const whenNear = new IntersectionObserver((entries) => {
      for (const entry of entries.filter((candidate) => candidate.isIntersecting)) {
        whenNear.unobserve(entry.target);
        loadFilm(tileOf.get(entry.target));
      }
    }, { rootMargin: '700px' });

    const whenSeen = new IntersectionObserver((entries) => {
      entries.filter((candidate) => candidate.isIntersecting).forEach((entry, position) => {
        whenSeen.unobserve(entry.target);
        setTimeout(() => play(tileOf.get(entry.target)), position * 500);
      });
    }, { threshold: 0.6 });

    for (const tile of tiles) {
      tile.frame.classList.add('wait');
      whenNear.observe(tile.element);
      whenSeen.observe(tile.element);
      tile.element.addEventListener('mouseenter', () => play(tile));
      tile.element.addEventListener('click', () => play(tile));
      tile.element.addEventListener('keydown', (event) => {
        if (event.key !== 'Enter' && event.key !== ' ') return;
        event.preventDefault();
        play(tile);
      });
    }
  };

  // Color guide: each line fades to the color that the next line starts in.
  const wrapWords = () => {
    for (const paragraph of part.querySelectorAll('.read')) {
      const words = paragraph.textContent.trim().split(/\s+/);
      paragraph.replaceChildren(...words.flatMap((word, position) => {
        const span = document.createElement('span');
        span.textContent = word;
        return position === 0 ? [span] : [' ', span];
      }));
    }
  };

  const colorLines = () => {
    for (const paragraph of part.querySelectorAll('.read')) {
      const box = paragraph.getBoundingClientRect();
      let line = -1;
      let lineTop = null;
      for (const word of paragraph.children) {
        if (word.offsetTop !== lineTop) {
          lineTop = word.offsetTop;
          line += 1;
        }
        const position = (word.getBoundingClientRect().left - box.left) / Math.max(1, box.width);
        const share = Math.round((line % 2 ? 1 - position : position) * 100);
        word.style.color = `color-mix(in oklab, var(--c2) ${share}%, var(--c1))`;
      }
    }
  };

  let shopFilm = null;
  let isStarting = false;
  const loadShopFilm = () => {
    shopFilm ??= fetchFilm(stage.dataset.film).catch(() => {
      shopFilm = null;
      return null;
    });
    return shopFilm;
  };

  const openShop = () => {
    shop.classList.remove('night', 'press');
    shop.classList.add('open');
  };

  const pressStart = async () => {
    if (isStarting) return;
    isStarting = true;
    scrollTo({ top: 0, behavior: scrollBehavior });
    if (prefersStillPictures) {
      openShop();
      isStarting = false;
      return;
    }

    shop.classList.remove('open');
    shop.classList.add('night', 'press');
    const patience = new Promise((resolve) => setTimeout(resolve, 2500, null));
    const film = await Promise.race([loadShopFilm(), patience]);
    if (!film) {
      openShop();
      isStarting = false;
      return;
    }

    playFilm(film, {
      place: (picture) => stage.insertBefore(picture, stage.lastElementChild),
      lastsMilliseconds: 4950,
      started: () => {
        setTimeout(() => shop.classList.remove('night', 'press'), 300);
        setTimeout(() => shop.classList.add('open'), 2700);
      },
      finished: () => {
        openShop();
        isStarting = false;
      },
    });
  };

  // The shop is dark only when this script can light it.
  shop.classList.add('night');
  if (!prefersStillPictures) {
    setTimeout(loadShopFilm, 600);
    animateTiles();
  }

  for (const button of part.querySelectorAll('[data-start]')) button.addEventListener('click', pressStart);
  for (const link of document.querySelectorAll('[data-start-link]')) {
    link.addEventListener('click', (event) => {
      event.preventDefault();
      pressStart();
    });
  }
  for (const link of part.querySelectorAll('[data-scroll]')) {
    link.addEventListener('click', (event) => {
      event.preventDefault();
      part.querySelector(link.hash).scrollIntoView({ behavior: scrollBehavior });
    });
  }
  for (const button of part.querySelectorAll('[data-copy]')) {
    const label = button.textContent;
    button.addEventListener('click', async () => {
      try {
        await navigator.clipboard.writeText(button.dataset.copy);
        button.textContent = 'Copied';
      } catch {
        button.textContent = 'Select and copy';
      }
      setTimeout(() => { button.textContent = label; }, 1800);
    });
  }

  part.classList.add('ready');
  wrapWords();
  colorLines();
  new ResizeObserver(colorLines).observe(document.body);
  document.fonts?.ready.then(colorLines);
}
