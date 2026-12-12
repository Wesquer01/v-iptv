/*
 * V iptv — app para LG webOS (Fase 6).
 *
 * Abas: Ao vivo · Filmes · Séries · Buscar.
 *   - Ao vivo: categorias → canais → player (cadeia de modos: HLS nativo → mpegts.js → hls.js → TS nativo).
 *   - Filmes: categorias → filmes → detalhes → player (continuar de onde parou).
 *   - Séries: categorias → séries → temporadas/episódios → player (próximo episódio automático).
 *   - Buscar: procura em canais, filmes e séries sem entrar nas categorias (decisão 0004:
 *     índice montado categoria por categoria, 3 por vez, salvo na TV e refeito após 24 h).
 *
 * Filmes e séries são carregados por categoria, nunca o catálogo inteiro (decisão 0002).
 *
 * Compatibilidade: webOS 5/6 usa Chromium 68–79 → nada de `?.`, `??` ou campos de classe.
 * Ainda não usa o núcleo Dart compilado para JS (packages/iptv_core): as regras de busca e de
 * leitura da API foram portadas à mão, com os mesmos critérios.
 *
 * Privacidade: URLs Xtream contêm usuário e senha — nunca vão para console/log nem para o índice
 * de busca. Senha guardada em localStorage (risco R3: webOS não tem cofre nativo).
 */
(function () {
  'use strict';

  // ================================================================== utilidades

  var KEY = {
    LEFT: 37, UP: 38, RIGHT: 39, DOWN: 40, ENTER: 13,
    BACK: 461, ESC: 27, BACKSPACE: 8,
    CH_UP: 33, CH_DOWN: 34,
    PLAY: 415, PAUSE: 19, PLAY_PAUSE: 10252, STOP: 413, FF: 417, RW: 412,
    RED: 403, GREEN: 404, YELLOW: 405, BLUE: 406
  };
  var STORE = 'viptv.v1';
  var PROGRESS = 'viptv.progress.v1';

  function $(id) { return document.getElementById(id); }

  function esc(s) {
    return String(s == null ? '' : s)
      .replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;').replace(/'/g, '&#39;');
  }

  function clamp(v, lo, hi) { return v < lo ? lo : (v > hi ? hi : v); }

  function loadStore() {
    try { return JSON.parse(localStorage.getItem(STORE)) || {}; } catch (e) { return {}; }
  }
  function saveStore(patch) {
    var s = loadStore();
    for (var k in patch) { if (patch.hasOwnProperty(k)) s[k] = patch[k]; }
    try { localStorage.setItem(STORE, JSON.stringify(s)); } catch (e) { /* cheio: ignora */ }
  }

  var toastTimer = null;
  function toast(text, ms) {
    var t = $('toast');
    t.textContent = text;
    t.classList.remove('hidden');
    clearTimeout(toastTimer);
    toastTimer = setTimeout(function () { t.classList.add('hidden'); }, ms || 2500);
  }

  function isBack(code) { return code === KEY.BACK || code === KEY.ESC || code === KEY.BACKSPACE; }

  function setMsg(id, text, isError) {
    var el = $(id);
    el.textContent = text || '';
    el.classList.toggle('error', !!isError);
  }

  /** 75 → "1:15"; 3725 → "1:02:05". */
  function fmtTime(secs) {
    secs = Math.max(0, Math.floor(secs || 0));
    var h = Math.floor(secs / 3600), m = Math.floor((secs % 3600) / 60), s = secs % 60;
    var two = function (v) { return (v < 10 ? '0' : '') + v; };
    return h ? h + ':' + two(m) + ':' + two(s) : m + ':' + two(s);
  }

  function imgTag(cls, src) {
    return src ? '<img class="' + cls + '" src="' + esc(src) + '" onerror="this.style.visibility=\'hidden\'">' : '<span class="' + cls + '"></span>';
  }

  function ratingText(r) {
    var n = parseFloat(r);
    return n > 0 ? '★ ' + (n > 10 ? n / 10 : n).toFixed(1).replace('.', ',') : '';
  }

  function yearOf(s) {
    var m = /(19|20)\d\d/.exec(String(s || ''));
    return m ? m[0] : '';
  }

  // ================================================================== progresso (continuar assistindo)

  var progressCache = null;
  function progressAll() {
    if (!progressCache) {
      try { progressCache = JSON.parse(localStorage.getItem(PROGRESS)) || {}; } catch (e) { progressCache = {}; }
    }
    return progressCache;
  }
  function progressGet(key) { return progressAll()[key] || null; }
  function progressSet(key, pos, dur) {
    var all = progressAll();
    all[key] = { p: Math.floor(pos), d: Math.floor(dur), t: Date.now() };
    var keys = Object.keys(all);
    if (keys.length > 400) {
      keys.sort(function (a, b) { return all[a].t - all[b].t; });
      for (var i = 0; i < keys.length - 400; i++) delete all[keys[i]];
    }
    try { localStorage.setItem(PROGRESS, JSON.stringify(all)); } catch (e) { /* cheio */ }
  }
  function isWatched(pr) { return !!(pr && pr.d > 0 && pr.p / pr.d >= 0.92); }
  function canResume(pr) { return !!(pr && pr.p >= 30 && !isWatched(pr)); }
  function progressLabel(pr) {
    if (isWatched(pr)) return '✓ assistido';
    if (canResume(pr)) return 'parou em ' + fmtTime(pr.p);
    return '';
  }

  // ================================================================== IndexedDB (índice de busca)

  // ================================================================== favoritos e histórico (por assinatura)

  var LIBRARY = 'viptv.library.v1';
  var HISTORY_MAX = 60;
  var libCache = null;
  function libAll() {
    if (!libCache) {
      try { libCache = JSON.parse(localStorage.getItem(LIBRARY) || '{}') || {}; } catch (e) { libCache = {}; }
    }
    return libCache;
  }
  function libFor() {
    var all = libAll();
    var k = app.source ? app.source.accountKey : '?';
    if (!all[k]) all[k] = { fav: [], hist: [] };
    return all[k];
  }
  function libSave() { try { localStorage.setItem(LIBRARY, JSON.stringify(libAll())); } catch (e) { /* cheio */ } }
  function libKey(it) { return it.type.charAt(0) + ':' + it.id; }
  /** Só o necessário para mostrar e abrir de novo. Nada de usuário/senha (URL só nos itens de demonstração). */
  function libEntry(it) {
    var e = { type: it.type, id: it.id, name: it.name, icon: it.icon || '', ext: it.ext || '', rating: it.rating || '', year: it.year || '' };
    if (it.num != null) e.num = it.num;
    if (it.url && app.isDemo) e.url = it.url;
    return e;
  }
  function indexByKey(list, it) {
    var k = libKey(it);
    for (var i = 0; i < list.length; i++) if (libKey(list[i]) === k) return i;
    return -1;
  }
  function isFav(it) { return !!it && indexByKey(libFor().fav, it) >= 0; }
  function toggleFav(it) {
    var lib = libFor();
    var idx = indexByKey(lib.fav, it);
    if (idx >= 0) lib.fav.splice(idx, 1); else lib.fav.unshift(libEntry(it));
    libSave();
    toast(idx >= 0 ? 'Removido dos favoritos' : '★ Adicionado aos favoritos');
  }
  function addHistory(it, sub) {
    var lib = libFor();
    var idx = indexByKey(lib.hist, it);
    if (idx >= 0) lib.hist.splice(idx, 1);
    var e = libEntry(it);
    e.at = Date.now();
    if (sub) e.sub = sub;
    lib.hist.unshift(e);
    if (lib.hist.length > HISTORY_MAX) lib.hist.length = HISTORY_MAX;
    libSave();
  }
  function whenText(t) {
    if (!t) return '';
    var d = new Date(t), now = new Date();
    var hm = ('0' + d.getHours()).slice(-2) + ':' + ('0' + d.getMinutes()).slice(-2);
    var day0 = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
    if (t >= day0) return 'hoje ' + hm;
    if (t >= day0 - 86400000) return 'ontem ' + hm;
    return ('0' + d.getDate()).slice(-2) + '/' + ('0' + (d.getMonth() + 1)).slice(-2) + ' ' + hm;
  }

  var idb = {
    db: null,
    open: function () {
      var self = this;
      if (self.db) return Promise.resolve(self.db);
      return new Promise(function (resolve, reject) {
        if (!window.indexedDB) { reject(new Error('sem IndexedDB')); return; }
        var req = indexedDB.open('viptv', 1);
        req.onupgradeneeded = function () { req.result.createObjectStore('kv'); };
        req.onsuccess = function () { self.db = req.result; resolve(self.db); };
        req.onerror = function () { reject(req.error); };
      });
    },
    get: function (key) {
      return this.open().then(function (db) {
        return new Promise(function (resolve, reject) {
          var r = db.transaction('kv', 'readonly').objectStore('kv').get(key);
          r.onsuccess = function () { resolve(r.result); };
          r.onerror = function () { reject(r.error); };
        });
      });
    },
    put: function (key, value) {
      return this.open().then(function (db) {
        return new Promise(function (resolve, reject) {
          var tx = db.transaction('kv', 'readwrite');
          tx.objectStore('kv').put(value, key);
          tx.oncomplete = function () { resolve(); };
          tx.onerror = function () { reject(tx.error); };
        });
      });
    }
  };

  // ================================================================== Xtream

  function XtreamError(message) { this.message = message; }

  /** Aceita "host:porta", "http://host:porta/" ou o link M3U completo (get.php?username=..&password=..). */
  function parseServerInput(raw) {
    var s = String(raw || '').trim();
    var out = { server: '', username: null, password: null };
    if (!s) return out;
    if (!/^https?:\/\//i.test(s)) s = 'http://' + s;
    var q = s.indexOf('?');
    if (q >= 0) {
      var query = s.substring(q + 1).split('&');
      for (var i = 0; i < query.length; i++) {
        var kv = query[i].split('=');
        var k = decodeURIComponent(kv[0] || '');
        var v = decodeURIComponent((kv[1] || '').replace(/\+/g, ' '));
        if (k === 'username') out.username = v;
        if (k === 'password') out.password = v;
      }
      s = s.substring(0, q);
    }
    s = s.replace(/\/(get|player_api|xmltv)\.php$/i, '').replace(/\/+$/, '');
    out.server = s;
    return out;
  }

  function Xtream(creds) {
    this.server = creds.server;
    this.username = creds.username;
    this.password = creds.password;
    /** Identifica a conta no índice de busca salvo (sem a senha). */
    this.accountKey = creds.server + '|' + creds.username;
  }

  Xtream.prototype.call = function (action, params) {
    var url = this.server + '/player_api.php?username=' + encodeURIComponent(this.username) +
      '&password=' + encodeURIComponent(this.password);
    if (action) url += '&action=' + encodeURIComponent(action);
    if (params) {
      for (var k in params) {
        if (params.hasOwnProperty(k)) url += '&' + encodeURIComponent(k) + '=' + encodeURIComponent(params[k]);
      }
    }
    var ctrl = typeof AbortController !== 'undefined' ? new AbortController() : null;
    var timer = setTimeout(function () { if (ctrl) ctrl.abort(); }, 30000);
    return fetch(url, ctrl ? { signal: ctrl.signal } : {}).then(function (r) {
      var code = r.status;
      if (code === 401 || code === 403) throw new XtreamError('Acesso negado pelo servidor. Confira usuário e senha ou se a assinatura está ativa.');
      if (code === 404) throw new XtreamError('Endereço não encontrado no servidor. Confira o endereço (e a porta, se houver).');
      if ((code >= 520 && code <= 530) || code === 502 || code === 503 || code === 504) {
        throw new XtreamError('O servidor do seu provedor não respondeu (erro ' + code + '). Tente mais tarde.');
      }
      if (code < 200 || code >= 300) throw new XtreamError('O servidor respondeu com erro ' + code + '.');
      return r.text();
    }, function (e) {
      if (e && e.name === 'AbortError') throw new XtreamError('O servidor demorou demais para responder.');
      throw new XtreamError('Não foi possível conectar ao servidor. Confira o endereço e a internet da TV.');
    }).then(function (body) {
      clearTimeout(timer);
      body = (body || '').replace(/^\s+/, '');
      if (!body) return [];
      if (body.charAt(0) !== '{' && body.charAt(0) !== '[') {
        throw new XtreamError('O servidor devolveu uma página em vez dos dados esperados (possível bloqueio ou endereço errado).');
      }
      try { return JSON.parse(body); } catch (e) { throw new XtreamError('Resposta do servidor corrompida ou incompleta.'); }
    }, function (e) { clearTimeout(timer); throw e; });
  };

  Xtream.prototype.login = function () {
    return this.call(null).then(function (json) {
      if (!json || !json.user_info) throw new XtreamError('O servidor respondeu, mas não parece ser um servidor Xtream. Confira o endereço.');
      var u = json.user_info;
      if (String(u.auth) !== '1') throw new XtreamError('Usuário ou senha incorretos.');
      if (u.status && String(u.status).toLowerCase() !== 'active') {
        throw new XtreamError('A assinatura não está ativa (status: ' + u.status + '). Fale com o seu provedor.');
      }
      var formats = Array.isArray(u.allowed_output_formats) ? u.allowed_output_formats : [];
      var exp = parseInt(u.exp_date, 10);
      return { formats: formats, expires: isNaN(exp) ? null : new Date(exp * 1000) };
    });
  };

  var CAT_ACTIONS = { live: 'get_live_categories', movies: 'get_vod_categories', series: 'get_series_categories' };
  var ITEM_ACTIONS = { live: 'get_live_streams', movies: 'get_vod_streams', series: 'get_series' };

  Xtream.prototype.categories = function (section) {
    return this.call(CAT_ACTIONS[section]).then(function (list) {
      if (!Array.isArray(list)) return [];
      return list.filter(function (c) { return c && c.category_id != null; }).map(function (c) {
        return { id: String(c.category_id), name: String(c.category_name || 'Sem nome') };
      });
    });
  };

  /** Itens de uma categoria. categoryId nulo só é permitido para Ao vivo (lista leve). */
  Xtream.prototype.items = function (section, categoryId) {
    return this.call(ITEM_ACTIONS[section], categoryId ? { category_id: categoryId } : null).then(function (list) {
      if (!Array.isArray(list)) return [];
      return list.map(function (s) { return mapItem(section, s); }).filter(function (x) { return x; });
    });
  };

  function mapItem(section, s) {
    if (!s) return null;
    if (section === 'live') {
      if (s.stream_id == null) return null;
      return { type: 'live', id: String(s.stream_id), num: s.num, name: String(s.name || 'Sem nome'), icon: s.stream_icon || '' };
    }
    if (section === 'movies') {
      if (s.stream_id == null) return null;
      return {
        type: 'movie', id: String(s.stream_id), name: String(s.name || 'Sem nome'), icon: s.stream_icon || '',
        rating: s.rating || s.rating_5based || '', ext: s.container_extension || 'mp4'
      };
    }
    if (s.series_id == null) return null;
    return {
      type: 'series', id: String(s.series_id), name: String(s.name || 'Sem nome'), icon: s.cover || '',
      rating: s.rating || '', year: yearOf(s.releaseDate || s.release_date || s.year)
    };
  }

  Xtream.prototype.movieInfo = function (id) {
    return this.call('get_vod_info', { vod_id: id }).then(function (j) {
      var i = (j && j.info && !Array.isArray(j.info)) ? j.info : {};
      var md = (j && j.movie_data) || {};
      return {
        plot: i.plot || i.description || '', year: yearOf(i.releasedate || i.release_date),
        duration: i.duration || '', genre: i.genre || '', cast: i.cast || i.actors || '',
        director: i.director || '', poster: i.movie_image || i.cover_big || '', rating: i.rating || '',
        ext: md.container_extension || ''
      };
    });
  };

  Xtream.prototype.seriesInfo = function (id) {
    return this.call('get_series_info', { series_id: id }).then(parseSeriesInfo);
  };

  function parseSeriesInfo(j) {
    var info = (j && j.info && !Array.isArray(j.info)) ? j.info : {};
    var eps = (j && j.episodes) || {};
    var seasons = {};
    function add(e, seasonHint) {
      if (!e || e.id == null) return;
      var s = parseInt(e.season != null ? e.season : seasonHint, 10);
      if (isNaN(s)) s = 0;
      var ei = (e.info && !Array.isArray(e.info)) ? e.info : {};
      (seasons[s] = seasons[s] || []).push({
        id: String(e.id), season: s, num: parseInt(e.episode_num, 10) || 0,
        title: cleanEpisodeTitle(String(e.title || '')), ext: e.container_extension || 'mp4',
        plot: ei.plot || '', duration: ei.duration || '', url: e.url || null
      });
    }
    if (Array.isArray(eps)) {
      eps.forEach(function (arr, idx) {
        if (Array.isArray(arr)) arr.forEach(function (e) { add(e, idx + 1); }); else add(arr, null);
      });
    } else {
      Object.keys(eps).forEach(function (k) {
        if (Array.isArray(eps[k])) eps[k].forEach(function (e) { add(e, k); });
      });
    }
    var nums = Object.keys(seasons).map(Number).sort(function (a, b) { return a - b; });
    return {
      name: info.name || '', plot: info.plot || '', cover: info.cover || '', genre: info.genre || '',
      year: yearOf(info.releaseDate || info.release_date), rating: info.rating || '', cast: info.cast || '',
      seasons: nums.map(function (n) {
        return {
          num: n, name: n === 0 ? 'Especiais' : 'Temporada ' + n,
          episodes: seasons[n].sort(function (a, b) { return a.num - b.num; })
        };
      })
    };
  }

  /** "Série X - S01E03 - O retorno" → "O retorno". */
  function cleanEpisodeTitle(t) {
    var c = t.replace(/^.*?S\d+\s*E\d+\s*[-–:]?\s*/i, '').trim();
    return c || t;
  }

  Xtream.prototype.mediaUrl = function (kind, id, ext) {
    return this.server + '/' + kind + '/' + encodeURIComponent(this.username) + '/' +
      encodeURIComponent(this.password) + '/' + id + '.' + ext;
  };

  // ================================================================== modo demonstração
  // Transmissões e vídeos públicos de teste, para conferir o app sem assinatura.

  var DEMO_LIVE = [
    { name: 'Mux — teste HLS (vários bitrates)', url: 'https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8' },
    { name: 'Apple — bipbop HLS 16:9', url: 'https://devstreaming-cdn.apple.com/videos/streaming/examples/bipbop_16x9/bipbop_16x9_variant.m3u8' },
    { name: 'Apple — HLS avançado (fMP4)', url: 'https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8' },
    { name: 'Endereço inválido (teste de erro)', url: 'https://invalid.example/nao-existe.m3u8' }
  ];
  // Vídeos curtos de teste (test-videos.co.uk, 10 s) e o trailer de Sintel (Blender, 52 s).
  var TV = 'https://test-videos.co.uk/vids/';
  var BBB_POSTER = 'https://upload.wikimedia.org/wikipedia/commons/c/c5/Big_buck_bunny_poster_big.jpg';
  var DEMO_FILMS = [
    { id: 'SintelTrailer', name: 'Sintel (trailer)', year: '2010', poster: '', url: 'https://download.blender.org/durian/trailer/sintel_trailer-480p.mp4', plot: 'Uma jovem procura o filhote de dragão que criou e que foi levado por um dragão adulto. Trailer de 52 s: bom para testar "continuar de onde parou".' },
    { id: 'BigBuckBunny', name: 'Big Buck Bunny (10 s)', year: '2008', poster: BBB_POSTER, url: TV + 'bigbuckbunny/mp4/h264/720/Big_Buck_Bunny_720_10s_1MB.mp4', plot: 'Um coelho gigante e bonachão decide dar o troco em três roedores que vivem implicando com ele.' },
    { id: 'Jellyfish', name: 'Águas-vivas (10 s)', year: '2015', poster: '', url: TV + 'jellyfish/mp4/h264/720/Jellyfish_720_10s_1MB.mp4', plot: 'Águas-vivas nadando. Vídeo de teste de imagem.' },
    { id: 'Sintel', name: 'Sintel (10 s)', year: '2010', poster: '', url: TV + 'sintel/mp4/h264/720/Sintel_720_10s_1MB.mp4', plot: 'Trecho de 10 s do filme aberto Sintel, da Blender Foundation.' }
  ];

  function DemoSource() { this.accountKey = 'demo'; }
  DemoSource.prototype.login = function () { return Promise.resolve({ formats: ['m3u8'], expires: null }); };
  DemoSource.prototype.categories = function (section) {
    var c = {
      live: [{ id: 'demo', name: 'Transmissões de teste' }, { id: 'big', name: 'Lista grande (3.000 itens)' }],
      movies: [{ id: 'open', name: 'Filmes abertos' }, { id: 'more', name: 'Mais filmes (2.000 itens)' }],
      series: [{ id: 'demo', name: 'Séries de teste' }]
    };
    return Promise.resolve(c[section]);
  };
  DemoSource.prototype.items = function (section, categoryId) {
    var out = [], i;
    if (section === 'live') {
      if (categoryId === 'big') {
        for (i = 0; i < 3000; i++) {
          var s = DEMO_LIVE[i % 3];
          out.push({ type: 'live', id: 'b' + i, num: i + 1, name: 'Canal de teste ' + (i + 1) + ' · ' + s.name, url: s.url });
        }
      } else {
        for (i = 0; i < DEMO_LIVE.length; i++) out.push({ type: 'live', id: 'd' + i, num: i + 1, name: DEMO_LIVE[i].name, url: DEMO_LIVE[i].url });
        if (!categoryId) out = out.concat(this.itemsSync('live-big-200'));
      }
    } else if (section === 'movies') {
      var films = DEMO_FILMS.map(function (f) {
        return { type: 'movie', id: 'demo-' + f.id, name: f.name, icon: f.poster, rating: '7.5', ext: 'mp4', url: f.url };
      });
      if (categoryId === 'more') {
        for (i = 0; i < 2000; i++) {
          var f = films[i % films.length];
          out.push({ type: 'movie', id: 'demo-more-' + i, name: 'Filme de teste ' + (i + 1) + ' (' + f.name + ')', icon: f.icon, ext: 'mp4', url: f.url });
        }
      } else {
        out = films;
      }
    } else {
      out = [
        { type: 'series', id: 'demo-curtas', name: 'Curtas de teste', icon: BBB_POSTER, year: '2014', rating: '8' },
        { type: 'series', id: 'demo-abertos', name: 'Filmes abertos — a série', icon: '', year: '2012', rating: '9' }
      ];
    }
    return Promise.resolve(out);
  };
  DemoSource.prototype.itemsSync = function () {
    var out = [];
    for (var i = 0; i < 200; i++) out.push({ type: 'live', id: 'b' + i, num: 100 + i, name: 'Canal de teste ' + (i + 1), url: DEMO_LIVE[i % 3].url });
    return out;
  };
  DemoSource.prototype.movieInfo = function (id) {
    var f = DEMO_FILMS.filter(function (x) { return 'demo-' + x.id === id; })[0] || DEMO_FILMS[0];
    return Promise.resolve({ plot: f.plot, year: f.year, duration: '', genre: 'Animação', cast: '', director: 'Blender Foundation', poster: f.poster, rating: '7.5', ext: 'mp4' });
  };
  DemoSource.prototype.seriesInfo = function (id) {
    function ep(season, num, f) {
      return { id: id + '-' + season + '-' + num, season: season, num: num, title: f.name, ext: 'mp4', plot: '', duration: '', url: f.url };
    }
    var shorts = DEMO_FILMS.slice(1);
    var s1 = shorts.map(function (f, i) { return ep(1, i + 1, f); });
    var s2 = DEMO_FILMS.map(function (f, i) { return ep(2, i + 1, f); });
    return Promise.resolve({
      name: id === 'demo-curtas' ? 'Curtas de teste' : 'Filmes abertos — a série',
      plot: 'Série de demonstração com vídeos públicos de teste. Serve para conferir temporadas, continuar assistindo e o próximo episódio automático.',
      cover: id === 'demo-curtas' ? BBB_POSTER : '',
      genre: 'Teste', year: '2014', rating: '8', cast: '',
      seasons: [{ num: 1, name: 'Temporada 1', episodes: s1 }, { num: 2, name: 'Temporada 2', episodes: s2 }]
    });
  };

  // ================================================================== lista virtual
  // Desenha só as linhas visíveis: listas de milhares de itens sem pesar na TV.

  function VList(el, renderRow, onActivate, onFocusChange) {
    this.el = el;
    this.renderRow = renderRow;
    this.onActivate = onActivate;
    this.onFocusChange = onFocusChange;
    this.items = [];
    this.index = 0;
    this.selected = -1;
    this.top = 0;
    this.rowH = 72 + 6; // altura + espaço (casar com --row-h no CSS)
    var self = this;
    el.addEventListener('click', function (e) {
      var i = self.rowIndexOf(e.target);
      if (i >= 0) { self.setIndex(i); self.onActivate(self.items[i], i); }
    });
    el.addEventListener('mouseover', function (e) {
      var i = self.rowIndexOf(e.target);
      if (i >= 0 && i !== self.index) self.setIndex(i);
    });
    el.addEventListener('wheel', function (e) {
      self.move(e.deltaY > 0 ? 3 : -3);
      e.preventDefault();
    });
  }

  VList.prototype.rowIndexOf = function (node) {
    while (node && node !== this.el) {
      if (node.getAttribute && node.getAttribute('data-i') != null) return parseInt(node.getAttribute('data-i'), 10);
      node = node.parentNode;
    }
    return -1;
  };

  VList.prototype.visibleRows = function () {
    return Math.max(1, Math.floor((this.el.clientHeight || 600) / this.rowH));
  };

  VList.prototype.setItems = function (items, index) {
    this.items = items || [];
    this.index = clamp(index || 0, 0, Math.max(0, this.items.length - 1));
    this.top = 0;
    this.draw();
  };

  VList.prototype.setIndex = function (i) {
    if (!this.items.length) return;
    this.index = clamp(i, 0, this.items.length - 1);
    this.draw();
    if (this.onFocusChange) this.onFocusChange(this.items[this.index], this.index);
  };

  VList.prototype.move = function (delta) { this.setIndex(this.index + delta); };

  VList.prototype.current = function () { return this.items[this.index]; };

  VList.prototype.draw = function () {
    var n = this.visibleRows();
    if (this.index < this.top) this.top = this.index;
    if (this.index >= this.top + n) this.top = this.index - n + 1;
    this.top = clamp(this.top, 0, Math.max(0, this.items.length - n));
    var html = '';
    var end = Math.min(this.items.length, this.top + n);
    for (var i = this.top; i < end; i++) {
      var it = this.items[i];
      var cls = 'row-item' + (i === this.index ? ' focused' : '') + (i === this.selected ? ' selected' : '') +
        (it.special ? ' special' : '');
      html += '<div class="' + cls + '" data-i="' + i + '">' + this.renderRow(it, i) + '</div>';
    }
    if (this.items.length > n) {
      var h = Math.max(40, Math.round(n / this.items.length * this.el.clientHeight));
      var y = Math.round(this.top / (this.items.length - n) * (this.el.clientHeight - h));
      html += '<div class="scrollbar" style="top:' + y + 'px;height:' + h + 'px"></div>';
    }
    this.el.innerHTML = html;
  };

  // ================================================================== estado geral

  var SECTIONS = [
    { id: 'live', name: 'Ao vivo' },
    { id: 'movies', name: 'Filmes' },
    { id: 'series', name: 'Séries' },
    { id: 'favs', name: 'Favoritos' },
    { id: 'history', name: 'Histórico' },
    { id: 'search', name: 'Buscar' }
  ];
  /** Abas que misturam canais, filmes e séries (mostram a etiqueta do tipo). */
  var MIXED = { search: 1, favs: 1, history: 1 };
  function isLibSection(id) { return id === 'favs' || id === 'history'; }

  var app = {
    screen: null,
    source: null,        // Xtream ou DemoSource
    account: null,       // { formats, expires }
    isDemo: false,
    section: 'live',
    zone: 'cats',        // 'tabs' | 'input' | 'cats' | 'items'
    tabIndex: 0,
    lastBackAt: 0,
    catReq: 0,
    itemReq: 0,
    cache: {}
  };

  var SCREENS = ['setup', 'browse', 'detail', 'series', 'player'];
  function showScreen(name) {
    for (var i = 0; i < SCREENS.length; i++) $('screen-' + SCREENS[i]).classList.toggle('hidden', SCREENS[i] !== name);
    app.screen = name;
    if (name !== 'browse' || app.zone !== 'input') $('search-input').blur();
  }

  function tryExit() {
    var now = Date.now();
    if (now - app.lastBackAt < 2500) {
      window.close();
      return;
    }
    app.lastBackAt = now;
    toast('Pressione Voltar de novo para sair');
  }

  /** Com cache em memória: voltar a uma categoria já aberta é instantâneo. */
  function cached(key, load) {
    if (app.cache[key]) return Promise.resolve(app.cache[key]);
    return load().then(function (v) { app.cache[key] = v; return v; });
  }
  function getCats(section) { return cached('c:' + section, function () { return app.source.categories(section); }); }
  function getItems(section, catId) { return cached('i:' + section + ':' + catId, function () { return app.source.items(section, catId); }); }

  // ================================================================== tela: configuração

  var setup = { fields: [], index: 0 };

  function initSetup() {
    setup.fields = [$('f-server'), $('f-user'), $('f-pass'), $('b-login'), $('b-demo')];
    for (var i = 0; i < setup.fields.length; i++) {
      (function (idx) {
        setup.fields[idx].addEventListener('focus', function () { setSetupFocus(idx, true); });
        setup.fields[idx].addEventListener('mouseover', function () { setSetupFocus(idx); });
      })(i);
    }
    $('b-login').addEventListener('click', doLogin);
    $('b-demo').addEventListener('click', startDemo);
    // Colar o link M3U completo preenche usuário e senha sozinho.
    $('f-server').addEventListener('change', function () {
      var p = parseServerInput($('f-server').value);
      if (p.username) { $('f-user').value = p.username; $('f-pass').value = p.password || ''; $('f-server').value = p.server; }
    });
  }

  function setSetupFocus(i, fromEvent) {
    setup.index = clamp(i, 0, setup.fields.length - 1);
    for (var k = 0; k < setup.fields.length; k++) setup.fields[k].classList.toggle('focus', k === setup.index);
    if (!fromEvent) setup.fields[setup.index].focus();
  }

  function showSetup(message, isError) {
    var c = loadStore().creds || {};
    $('f-server').value = c.server || '';
    $('f-user').value = c.username || '';
    $('f-pass').value = c.password || '';
    setMsg('setup-msg', message || '', isError);
    showScreen('setup');
    setSetupFocus(c.server ? 3 : 0);
  }

  function setupKey(e) {
    var code = e.keyCode;
    var el = setup.fields[setup.index];
    var isInput = el.tagName === 'INPUT';
    if (code === KEY.DOWN) { setSetupFocus(setup.index + 1); e.preventDefault(); return; }
    if (code === KEY.UP) { setSetupFocus(setup.index - 1); e.preventDefault(); return; }
    if (!isInput && code === KEY.RIGHT) { setSetupFocus(setup.index + 1); e.preventDefault(); return; }
    if (!isInput && code === KEY.LEFT) { setSetupFocus(setup.index - 1); e.preventDefault(); return; }
    if (code === KEY.ENTER) {
      if (isInput) { setSetupFocus(setup.index + 1); } else { el.click(); }
      e.preventDefault();
      return;
    }
    if (code === KEY.BACK || code === KEY.ESC || (code === KEY.BACKSPACE && !isInput)) {
      e.preventDefault();
      if (app.source) { showScreen('browse'); renderBrowseFocus(); } else { tryExit(); }
    }
  }

  function doLogin() {
    var p = parseServerInput($('f-server').value);
    var creds = {
      server: p.server,
      username: p.username || $('f-user').value.trim(),
      password: p.password != null ? p.password : $('f-pass').value
    };
    if (!creds.server || !creds.username || !creds.password) {
      setMsg('setup-msg', 'Preencha endereço, usuário e senha.', true);
      return;
    }
    setMsg('setup-msg', 'Conectando…');
    var x = new Xtream(creds);
    x.login().then(function (acc) {
      saveStore({ creds: creds, section: 'live', pos: {} });
      enterBrowse(x, acc, false);
    }, function (err) {
      setMsg('setup-msg', err && err.message ? err.message : 'Erro inesperado.', true);
    });
  }

  function startDemo() {
    var d = new DemoSource();
    d.login().then(function (acc) { enterBrowse(d, acc, true); });
  }

  function logout() {
    search.token++;
    app.source = null;
    if (app.isDemo) { showSetup(''); return; }
    showSetup('Altere os dados e escolha Entrar.');
    setSetupFocus(0);
  }

  // ================================================================== tela: navegação (abas + 2 colunas)

  var cats, items;

  /** Lembra categoria/item por aba (não no modo demonstração). */
  function savePos(section, patch) {
    if (app.isDemo) return;
    var pos = loadStore().pos || {};
    var p = pos[section] || {};
    for (var k in patch) { if (patch.hasOwnProperty(k)) p[k] = patch[k]; }
    pos[section] = p;
    saveStore({ pos: pos });
  }
  function getPos(section) { return ((loadStore().pos || {})[section]) || {}; }

  var TYPE_NAMES = { live: 'Ao vivo', movie: 'Filme', series: 'Série' };

  function renderItemRow(it) {
    var badge = MIXED[app.section] ? '<span class="badge">' + TYPE_NAMES[it.type] + '</span>' : '';
    var star = isFav(it) ? '<span class="fav">★</span>' : '';
    var inHistory = app.section === 'history';
    var meta;
    if (it.type === 'live') {
      meta = inHistory ? whenText(it.at) : '';
      return '<span class="num">' + esc(it.num != null ? it.num : '') + '</span>' + imgTag('logo', it.icon) +
        star + '<span class="name">' + esc(it.name) + '</span>' +
        (meta ? '<span class="count">' + esc(meta) + '</span>' : '') + badge;
    }
    if (it.type === 'movie') {
      meta = progressLabel(progressGet('m:' + it.id)) || (inHistory ? whenText(it.at) : ratingText(it.rating));
    } else if (inHistory) {
      meta = [it.sub, whenText(it.at)].filter(function (x) { return x; }).join(' · ');
    } else {
      meta = [it.year, ratingText(it.rating)].filter(function (x) { return x; }).join(' · ');
    }
    return imgTag('poster', it.icon) + star + '<span class="name">' + esc(it.name) + '</span>' +
      (meta ? '<span class="count">' + esc(meta) + '</span>' : '') + badge;
  }

  function initBrowse() {
    cats = new VList($('list-cats'), function (c) {
      return '<span class="name">' + esc(c.name) + '</span>' + (c.hint ? '<span class="count">' + esc(c.hint) + '</span>' : '');
    }, function (c, i) {
      if (c.special === 'logout') { logout(); return; }
      if (c.special === 'clear') {
        libFor().hist = [];
        libSave();
        renderLibrary(0);
        toast('Histórico limpo');
        return;
      }
      if (MIXED[app.section]) { if (items.items.length) setZone('items'); return; }
      openCategory(i, true);
    }, function (c, i) {
      setZone('cats');
      if (c && !c.special) {
        if (app.section === 'search') runSearch();
        else if (isLibSection(app.section)) renderLibrary(0);
      }
    });

    items = new VList($('list-items'), renderItemRow, function (it, i) {
      activateItem(it, i);
    }, function (it, i) {
      setZone('items');
      if (!MIXED[app.section]) savePos(app.section, { item: i });
    });

    var tabs = $('tabs');
    tabs.innerHTML = SECTIONS.map(function (s, i) {
      return '<span class="tab" data-t="' + i + '">' + (s.id === 'search' ? '⌕ ' : '') + esc(s.name) + '</span>';
    }).join('');
    tabs.addEventListener('click', function (e) {
      var t = e.target.getAttribute && e.target.getAttribute('data-t');
      if (t != null) { app.tabIndex = +t; setZone('tabs'); selectSection(SECTIONS[+t].id); }
    });

    var input = $('search-input');
    input.addEventListener('input', function () {
      clearTimeout(search.typeTimer);
      search.typeTimer = setTimeout(runSearch, 250);
    });
    input.addEventListener('focus', function () { if (app.section === 'search') setZone('input'); });
  }

  function enterBrowse(source, account, isDemo) {
    app.source = source;
    app.account = account;
    app.isDemo = isDemo;
    app.cache = {};
    search.entries = null;
    search.token++;
    var info = isDemo ? 'Modo demonstração' : 'Assinatura ativa';
    if (account.expires) info += ' · vence em ' + account.expires.toLocaleDateString('pt-BR');
    $('acct').textContent = info;
    showScreen('browse');
    var section = isDemo ? 'live' : (loadStore().section || 'live');
    if (section === 'search') section = 'live';
    app.zone = 'cats';
    selectSection(section);
  }

  function selectSection(id) {
    app.section = id;
    for (var i = 0; i < SECTIONS.length; i++) if (SECTIONS[i].id === id) app.tabIndex = i;
    if (!app.isDemo) saveStore({ section: id });
    var isSearch = id === 'search';
    $('col-cats').classList.toggle('searching', isSearch);
    $('search-box').classList.toggle('hidden', !isSearch);
    cats.selected = -1;
    cats.setItems([]);
    items.setItems([]);
    renderBrowseFocus();

    if (isSearch) { enterSearch(); return; }
    if (isLibSection(id)) { enterLibrary(); return; }

    $('cats-title').textContent = 'Categorias';
    $('items-title').textContent = SECTIONS[app.tabIndex].name;
    setMsg('items-msg', 'Carregando categorias…');
    var req = ++app.catReq;
    getCats(id).then(function (list) {
      if (req !== app.catReq) return;
      var catItems = list.slice();
      // "Todos" só para canais: o catálogo inteiro de filmes/séries é pesado demais (decisão 0002).
      if (id === 'live') catItems.unshift({ id: null, name: 'Todos os canais' });
      catItems.push({ special: 'logout', name: app.isDemo ? 'Sair da demonstração' : 'Trocar assinatura' });
      var pos = getPos(id);
      var catIdx = app.isDemo ? (id === 'live' ? 1 : 0) : clamp(pos.cat || 0, 0, Math.max(0, catItems.length - 2));
      cats.setItems(catItems, catIdx);
      if (catItems.length > 1) openCategory(catIdx, false, app.isDemo ? 0 : pos.item);
      else setMsg('items-msg', 'Nenhuma categoria.');
    }, function (err) {
      if (req !== app.catReq) return;
      setMsg('items-msg', err.message, true);
      cats.setItems([{ special: 'logout', name: 'Trocar assinatura' }]);
    });
  }

  function openCategory(i, focusItems, itemIndex) {
    var cat = cats.items[i];
    var section = app.section;
    cats.selected = i;
    cats.draw();
    $('items-title').textContent = cat.name;
    items.setItems([]);
    setMsg('items-msg', section === 'live' ? 'Carregando canais…' : 'Carregando…');
    var req = ++app.itemReq;
    savePos(section, { cat: i });
    getItems(section, cat.id).then(function (list) {
      if (req !== app.itemReq || section !== app.section) return; // usuário já trocou
      setMsg('items-msg', list.length ? '' : 'Nada nesta categoria.');
      items.setItems(list, itemIndex || 0);
      if (focusItems && list.length) setZone('items');
    }, function (err) {
      if (req !== app.itemReq) return;
      setMsg('items-msg', err.message, true);
    });
  }

  function activateItem(it, i) {
    if (it.type === 'live') {
      // Zapear só entre canais (na busca a lista mistura filmes e séries).
      var lives = items.items.filter(function (x) { return x.type === 'live'; });
      openLive(lives, lives.indexOf(it));
    } else if (it.type === 'movie') {
      openMovie(it);
    } else {
      openSeries(it);
    }
  }

  function setZone(zone) {
    app.zone = zone;
    renderBrowseFocus();
  }

  function renderBrowseFocus() {
    $('col-cats').classList.toggle('active', app.zone === 'cats' || app.zone === 'input');
    $('col-cats').classList.toggle('typing', app.zone === 'input');
    $('col-items').classList.toggle('active', app.zone === 'items');
    var tabs = $('tabs').children;
    for (var i = 0; i < tabs.length; i++) {
      tabs[i].classList.toggle('current', SECTIONS[i].id === app.section);
      tabs[i].classList.toggle('focus', app.zone === 'tabs' && i === app.tabIndex);
    }
    var input = $('search-input');
    input.classList.toggle('focus', app.zone === 'input');
    if (app.zone === 'input' && app.screen === 'browse') { if (document.activeElement !== input) input.focus(); }
    else if (document.activeElement === input) input.blur();
  }

  function moveTab(delta) {
    var i = clamp(app.tabIndex + delta, 0, SECTIONS.length - 1);
    if (i === app.tabIndex) return;
    app.tabIndex = i;
    selectSection(SECTIONS[i].id);
  }

  function browseKey(e) {
    var code = e.keyCode;
    if (app.zone === 'tabs') {
      if (code === KEY.LEFT) moveTab(-1);
      else if (code === KEY.RIGHT) moveTab(1);
      else if (code === KEY.DOWN || code === KEY.ENTER) setZone(app.section === 'search' ? 'input' : 'cats');
      else if (isBack(code)) tryExit();
      else return;
      e.preventDefault();
      return;
    }
    if (app.zone === 'input') {
      // Setas ◀ ▶ e Backspace ficam com o campo de texto (teclado virtual da TV).
      if (code === KEY.UP) setZone('tabs');
      else if (code === KEY.DOWN) setZone('cats');
      else if (code === KEY.ENTER) { runSearch(); if (items.items.length) setZone('items'); }
      else if (code === KEY.BACK || code === KEY.ESC) setZone('cats');
      else return;
      e.preventDefault();
      return;
    }
    var list = app.zone === 'cats' ? cats : items;
    var page = list.visibleRows() - 1;
    switch (code) {
      case KEY.UP:
        if (list.index === 0 || !list.items.length) {
          setZone(app.section === 'search' && app.zone === 'cats' ? 'input' : 'tabs');
        } else list.move(-1);
        break;
      case KEY.DOWN: list.move(1); break;
      case KEY.CH_UP: list.move(-page); break;
      case KEY.CH_DOWN: list.move(page); break;
      case KEY.RIGHT:
        if (app.zone === 'cats' && items.items.length) setZone('items');
        break;
      case KEY.LEFT:
        if (app.zone === 'items') setZone('cats');
        break;
      case KEY.ENTER:
        if (list.items.length) list.onActivate(list.current(), list.index);
        break;
      default:
        if (isBack(code)) {
          if (app.zone === 'items') setZone('cats'); else tryExit();
        } else {
          return;
        }
    }
    e.preventDefault();
  }

  // ================================================================== abas Favoritos e Histórico

  function enterLibrary() {
    var isH = app.section === 'history';
    $('cats-title').textContent = isH ? 'Histórico' : 'Favoritos';
    var filters = SEARCH_FILTERS.map(function (f) { return { kind: f.kind, name: f.name }; });
    if (isH) filters.push({ special: 'clear', name: 'Limpar histórico' });
    filters.push({ special: 'logout', name: app.isDemo ? 'Sair da demonstração' : 'Trocar assinatura' });
    cats.setItems(filters, 0);
    renderLibrary(0);
  }

  /** Redesenha a lista (favoritos ou histórico) com o filtro escolhido à esquerda. */
  function renderLibrary(itemIndex) {
    var isH = app.section === 'history';
    var all = isH ? libFor().hist : libFor().fav;
    var kind = currentFilter();
    var list = kind ? all.filter(function (e) { return e.type === kind; }) : all.slice();
    for (var i = 0; i < cats.items.length; i++) {
      var f = cats.items[i];
      if (f.special) continue;
      f.hint = String(f.kind ? all.filter(function (e) { return e.type === f.kind; }).length : all.length);
    }
    cats.draw();
    $('items-title').textContent = (isH ? 'Assistidos recentemente' : 'Seus favoritos') + (list.length ? ' (' + list.length + ')' : '');
    items.setItems(list, clamp(itemIndex || 0, 0, Math.max(0, list.length - 1)));
    setMsg('items-msg', list.length ? '' : (isH
      ? 'Nada assistido ainda. Os canais, filmes e séries que você abrir aparecem aqui.'
      : 'Nenhum favorito ainda. Sobre um canal, filme ou série, segure OK (ou aperte o botão amarelo) para favoritar.'));
    if (!list.length && app.zone === 'items') setZone('cats');
  }

  /** Volta para a lista depois do player/detalhes, já com o histórico e as marcas atualizados. */
  function refreshItems(it) {
    if (isLibSection(app.section)) {
      renderLibrary(0);
      var idx = it ? indexByKey(items.items, it) : -1;
      if (idx >= 0) items.setIndex(idx);
    } else {
      items.draw();
    }
  }

  // ================================================================== busca global (decisão 0004)

  var search = {
    entries: null,       // [{type,id,name,icon,ext,num,rating,year,key}]
    builtAt: 0,
    building: false,
    progress: '',
    token: 0,
    typeTimer: null,
    rerunTimer: null
  };
  var INDEX_MAX_AGE = 24 * 3600 * 1000;
  var SEARCH_FILTERS = [
    { kind: null, name: 'Tudo' },
    { kind: 'live', name: 'Ao vivo' },
    { kind: 'movie', name: 'Filmes' },
    { kind: 'series', name: 'Séries' }
  ];

  var ACCENT_FROM = 'áàâãäåéèêëíìîïóòôõöúùûüçñýÿ';
  var ACCENT_TO = 'aaaaaaeeeeiiiiooooouuuucnyy';

  /** Igual ao searchKey do núcleo: minúsculas, sem acento, pontuação vira um espaço. */
  function searchKey(s) {
    var out = '', pendingSpace = false;
    var str = String(s || '').toLowerCase();
    for (var i = 0; i < str.length; i++) {
      var ch = str.charAt(i);
      var ai = ACCENT_FROM.indexOf(ch);
      if (ai >= 0) ch = ACCENT_TO.charAt(ai);
      var c = ch.charCodeAt(0);
      var alnum = (c >= 0x61 && c <= 0x7a) || (c >= 0x30 && c <= 0x39);
      var keep = alnum || (c > 0x7f && ai < 0 && !isPunct(c));
      if (!keep) { pendingSpace = out.length > 0; continue; }
      if (pendingSpace) { out += ' '; pendingSpace = false; }
      out += ch;
    }
    return out;
  }
  function isPunct(c) {
    return (c >= 0x2000 && c <= 0x206f) || (c >= 0x3000 && c <= 0x303f) || c === 0x00a0 ||
      (c >= 0x00a1 && c <= 0x00bf) || c === 0x00d7 || c === 0x00f7;
  }

  /** Igual ao searchCatalog do núcleo: todas as palavras, em qualquer ordem; mais parecidos primeiro. */
  function searchCatalog(entries, query, kind, limit) {
    var q = searchKey(query);
    if (!q) return [];
    var words = q.split(' ');
    var scored = [];
    for (var i = 0; i < entries.length; i++) {
      var e = entries[i];
      if (kind && e.type !== kind) continue;
      var key = e.key, all = true, w;
      for (w = 0; w < words.length; w++) { if (key.indexOf(words[w]) < 0) { all = false; break; } }
      if (!all) continue;
      var score;
      if (key === q) score = 0;
      else if (key.indexOf(q) === 0) score = 1;
      else {
        score = 2;
        for (w = 0; w < words.length; w++) {
          if (key.indexOf(words[w]) !== 0 && key.indexOf(' ' + words[w]) < 0) { score = 3; break; }
        }
      }
      scored.push({ s: score, e: e });
    }
    scored.sort(function (a, b) {
      if (a.s !== b.s) return a.s - b.s;
      if (a.e.key.length !== b.e.key.length) return a.e.key.length - b.e.key.length;
      return a.e.key < b.e.key ? -1 : (a.e.key > b.e.key ? 1 : 0);
    });
    return scored.slice(0, limit || 200).map(function (x) { return x.e; });
  }

  /** Formato compacto salvo na TV: nada de usuário/senha/URL de reprodução. */
  function packEntry(it) {
    return [it.type.charAt(0), it.id, it.name, it.icon || '', it.ext || '', it.num != null ? it.num : '', it.rating || '', it.year || ''];
  }
  function unpackEntry(a) {
    var type = a[0] === 'l' ? 'live' : (a[0] === 'm' ? 'movie' : 'series');
    var it = { type: type, id: a[1], name: a[2], icon: a[3], ext: a[4] || 'mp4', rating: a[6], year: a[7] };
    if (a[5] !== '') it.num = a[5];
    return it;
  }
  function withKey(it) { it.key = searchKey(it.name); return it; }

  function enterSearch() {
    $('cats-title').textContent = 'Buscar';
    $('items-title').textContent = 'Resultados';
    var filters = SEARCH_FILTERS.map(function (f) { return { kind: f.kind, name: f.name }; });
    filters.push({ special: 'logout', name: app.isDemo ? 'Sair da demonstração' : 'Trocar assinatura' });
    cats.setItems(filters, 0);
    // Navegando pelas abas, não abre o teclado da TV sozinho.
    setZone(app.zone === 'tabs' ? 'tabs' : 'input');
    ensureIndex();
    runSearch();
  }

  function currentFilter() {
    var f = cats.current();
    return f && !f.special ? f.kind : null;
  }

  function runSearch() {
    if (app.section !== 'search') return;
    var q = $('search-input').value;
    var status = search.building ? search.progress : '';
    if (!searchKey(q)) {
      items.setItems([]);
      setMsg('items-msg', status || 'Digite o nome de um canal, filme ou série.');
      updateFilterHints(null);
      return;
    }
    if (!search.entries) { items.setItems([]); setMsg('items-msg', status || 'Preparando a busca…'); return; }
    var res = searchCatalog(search.entries, q, currentFilter(), 200);
    items.setItems(res, 0);
    updateFilterHints(q);
    setMsg('items-msg', res.length ? '' : (status ? status : 'Nada encontrado.'));
    if (res.length && status) $('items-title').textContent = 'Resultados (' + status + ')';
    else $('items-title').textContent = res.length >= 200 ? 'Resultados (200 primeiros)' : 'Resultados' + (res.length ? ' (' + res.length + ')' : '');
  }

  /** Mostra quantos resultados há em cada filtro. */
  function updateFilterHints(q) {
    for (var i = 0; i < cats.items.length; i++) {
      var f = cats.items[i];
      if (f.special) continue;
      f.hint = q && search.entries ? String(searchCatalog(search.entries, q, f.kind, 999).length).replace(/^999$/, '999+') : '';
    }
    cats.draw();
  }

  /** Re-executa a busca enquanto o índice cresce (no máximo 1x por segundo). */
  function scheduleRerun() {
    if (search.rerunTimer) return;
    search.rerunTimer = setTimeout(function () {
      search.rerunTimer = null;
      if (app.screen === 'browse' && app.section === 'search') runSearch();
    }, 1000);
  }

  function ensureIndex() {
    if (search.building) return;
    if (search.entries && Date.now() - search.builtAt < INDEX_MAX_AGE) return;
    var token = search.token;
    var key = 'search:' + app.source.accountKey;
    if (search.entries || app.isDemo) { buildIndex(token, key); return; }
    idb.get(key).then(function (saved) {
      if (token !== search.token) return;
      if (saved && saved.entries) {
        search.entries = saved.entries.map(function (a) { return withKey(unpackEntry(a)); });
        search.builtAt = saved.builtAt || 0;
        runSearch();
      }
      if (!saved || Date.now() - (saved.builtAt || 0) >= INDEX_MAX_AGE) buildIndex(token, key);
    }, function () {
      if (token === search.token) buildIndex(token, key);
    });
  }

  /**
   * Monta o índice: canais numa chamada só (lista leve); filmes e séries categoria por categoria,
   * 3 de cada vez. Os resultados aparecem enquanto monta. Categoria que falha é pulada.
   * Se já havia índice salvo, ele continua valendo até o novo terminar.
   */
  function buildIndex(token, key) {
    var source = app.source;
    var fresh = [];
    var useFresh = !search.entries;  // sem índice antigo: mostra o novo enquanto monta
    if (useFresh) search.entries = fresh;
    search.building = true;
    var done = 0, total = 0, failed = 0;
    function status() {
      search.progress = 'montando índice ' + done + '/' + total + ' categorias';
      scheduleRerun();
    }
    function addAll(list) {
      for (var i = 0; i < list.length; i++) fresh.push(withKey(list[i]));
    }
    var jobs = [];
    var liveP = source.items('live', null).then(addAll, function () { failed++; });
    var catsP = Promise.all([
      source.categories('movies').catch(function () { return []; }),
      source.categories('series').catch(function () { return []; })
    ]).then(function (r) {
      r[0].forEach(function (c) { jobs.push({ section: 'movies', id: c.id }); });
      r[1].forEach(function (c) { jobs.push({ section: 'series', id: c.id }); });
      total = jobs.length;
      status();
      return new Promise(function (resolve) {
        var next = 0, running = 0;
        function pump() {
          if (token !== search.token) { resolve(); return; }
          if (next >= jobs.length && running === 0) { resolve(); return; }
          while (running < 3 && next < jobs.length) {
            var job = jobs[next++];
            running++;
            (function (job) {
              return source.items(job.section, job.id).then(function (list) {
                // A navegação por categorias aproveita o que a busca já baixou.
                if (token === search.token) app.cache['i:' + job.section + ':' + job.id] = list;
                return list;
              });
            })(job).then(addAll, function () { failed++; }).then(function () {
              running--; done++; status(); pump();
            });
          }
        }
        pump();
      });
    });
    Promise.all([liveP, catsP]).then(function () {
      if (token !== search.token) return;
      search.building = false;
      search.progress = '';
      search.entries = fresh;
      search.builtAt = Date.now();
      runSearch();
      // Não salva índice incompleto por falha geral (ex.: sem internet).
      // Modo demonstração não salva (os itens de teste guardam a URL, que o formato compacto descarta).
      if (!app.isDemo && fresh.length && failed <= Math.max(2, total / 4)) {
        idb.put(key, { builtAt: search.builtAt, entries: fresh.map(packEntry) }).catch(function () {});
      }
    });
  }

  // ================================================================== tela: detalhes do filme

  var detail = { item: null, info: null, buttons: [], index: 0, req: 0 };

  function openMovie(it) {
    detail.item = it;
    detail.info = null;
    detail.buttons = [];
    var req = ++detail.req;
    $('detail-title').textContent = it.name;
    $('detail-meta').textContent = ratingText(it.rating);
    $('detail-plot').textContent = '';
    $('detail-extra').textContent = '';
    setPoster('detail-poster', it.icon);
    setMsg('detail-msg', 'Carregando detalhes…');
    showScreen('detail');
    renderDetailButtons();
    cached('mi:' + it.id, function () { return app.source.movieInfo(it.id); }).then(function (info) {
      if (req !== detail.req) return;
      detail.info = info;
      setMsg('detail-msg', '');
      $('detail-meta').textContent = [info.year, info.duration, info.genre, ratingText(info.rating || it.rating)]
        .filter(function (x) { return x; }).join(' · ');
      $('detail-plot').textContent = info.plot || 'Sem sinopse.';
      $('detail-extra').textContent = [info.director ? 'Direção: ' + info.director : '', info.cast ? 'Elenco: ' + info.cast : '']
        .filter(function (x) { return x; }).join('\n');
      if (info.poster) setPoster('detail-poster', info.poster);
    }, function () {
      if (req !== detail.req) return;
      setMsg('detail-msg', 'Não foi possível carregar os detalhes, mas dá para assistir.');
    });
  }

  function setPoster(id, src) {
    var el = $(id);
    el.style.visibility = src ? 'visible' : 'hidden';
    el.onerror = function () { el.style.visibility = 'hidden'; };
    if (src) el.src = src; else el.removeAttribute('src');
  }

  function renderDetailButtons() {
    var it = detail.item;
    var pr = progressGet('m:' + it.id);
    var keep = detail.buttons.length ? detail.index : 0;
    var hadFav = detail.buttons.length && detail.buttons[keep] && detail.buttons[keep].fav;
    detail.buttons = canResume(pr)
      ? [{ label: '▶ Continuar de ' + fmtTime(pr.p), start: pr.p }, { label: 'Assistir do início', start: 0 }]
      : [{ label: isWatched(pr) ? '▶ Assistir de novo' : '▶ Assistir', start: 0 }];
    detail.buttons.push({ label: isFav(it) ? '★ Nos favoritos' : '☆ Favoritar', fav: true });
    // Depois de favoritar, o foco continua no botão de favorito.
    detail.index = hadFav ? detail.buttons.length - 1 : 0;
    var box = $('detail-buttons');
    box.innerHTML = detail.buttons.map(function (b, i) {
      return '<button class="btn' + (i === 0 ? ' primary' : '') + '" data-b="' + i + '">' + esc(b.label) + '</button>';
    }).join('');
    box.onclick = function (e) {
      var b = e.target.getAttribute && e.target.getAttribute('data-b');
      if (b != null) { detail.index = +b; pressDetailButton(); }
    };
    renderDetailFocus();
  }

  function renderDetailFocus() {
    var bs = $('detail-buttons').children;
    for (var i = 0; i < bs.length; i++) bs[i].classList.toggle('focus', i === detail.index);
  }

  function pressDetailButton() {
    var b = detail.buttons[detail.index];
    if (b.fav) { toggleFav(detail.item); renderDetailButtons(); return; }
    playMovie(b.start);
  }

  function playMovie(startAt) {
    var it = detail.item;
    addHistory(it);
    var ext = (detail.info && detail.info.ext) || it.ext || 'mp4';
    openVod({
      title: it.name,
      subtitle: [detail.info && detail.info.year, 'Filme'].filter(function (x) { return x; }).join(' · '),
      url: it.url || app.source.mediaUrl('movie', it.id, ext),
      key: 'm:' + it.id,
      startAt: startAt,
      back: function () { showScreen('detail'); renderDetailButtons(); }
    });
  }

  function detailKey(e) {
    var code = e.keyCode;
    if (code === KEY.LEFT) detail.index = clamp(detail.index - 1, 0, detail.buttons.length - 1);
    else if (code === KEY.RIGHT) detail.index = clamp(detail.index + 1, 0, detail.buttons.length - 1);
    else if (code === KEY.ENTER) { pressDetailButton(); return; }
    else if (code === KEY.PLAY) { playMovie(detail.buttons[0].start); return; }
    else if (isBack(code)) { backToBrowse(detail.item); return; }
    else return;
    renderDetailFocus();
    e.preventDefault();
  }

  function backToBrowse(it) {
    showScreen('browse');
    refreshItems(it);      // atualiza "parou em…/✓ assistido", favoritos e histórico
    renderBrowseFocus();
  }

  // ================================================================== tela: série (temporadas e episódios)

  var series = { item: null, info: null, zone: 'episodes', flat: [], req: 0 };
  var seasonsList, episodesList;

  function initSeries() {
    seasonsList = new VList($('list-seasons'), function (s) {
      var watched = s.episodes.filter(function (ep) { return isWatched(progressGet('e:' + ep.id)); }).length;
      return '<span class="name">' + esc(s.name) + '</span><span class="count">' +
        (watched ? watched + '/' : '') + s.episodes.length + ' ep.</span>';
    }, function (s, i) {
      showSeason(i, 0);
      if (episodesList.items.length) setSeriesZone('episodes');
    }, function (s, i) {
      setSeriesZone('seasons');
      showSeason(i, 0);
    });

    episodesList = new VList($('list-episodes'), function (ep) {
      var pr = progressGet('e:' + ep.id);
      var meta = progressLabel(pr) || ep.duration || '';
      return '<span class="num">E' + esc(ep.num || '') + '</span><span class="name">' + esc(ep.title) + '</span>' +
        (meta ? '<span class="count">' + esc(meta) + '</span>' : '');
    }, function (ep) {
      playEpisode(ep);
    }, function () { setSeriesZone('episodes'); });
  }

  function openSeries(it) {
    series.item = it;
    series.info = null;
    series.flat = [];
    var req = ++series.req;
    $('series-title').textContent = it.name;
    $('series-meta').textContent = [it.year, ratingText(it.rating)].filter(function (x) { return x; }).join(' · ');
    $('series-plot').textContent = '';
    $('series-resume').textContent = '';
    renderSeriesFav();
    setPoster('series-poster', it.icon);
    seasonsList.setItems([]);
    episodesList.setItems([]);
    setMsg('series-msg', 'Carregando temporadas…');
    showScreen('series');
    cached('si:' + it.id, function () { return app.source.seriesInfo(it.id); }).then(function (info) {
      if (req !== series.req) return;
      series.info = info;
      series.flat = [];
      info.seasons.forEach(function (s) { series.flat = series.flat.concat(s.episodes); });
      $('series-meta').textContent = [info.year || it.year, info.genre, ratingText(info.rating || it.rating)]
        .filter(function (x) { return x; }).join(' · ');
      $('series-plot').textContent = info.plot || '';
      if (info.cover) setPoster('series-poster', info.cover);
      if (!series.flat.length) { setMsg('series-msg', 'Nenhum episódio disponível.'); return; }
      setMsg('series-msg', '');
      focusResumeEpisode();
    }, function (err) {
      if (req !== series.req) return;
      setMsg('series-msg', err.message, true);
    });
  }

  /** Abre na temporada/episódio de onde o usuário parou (ou no próximo, se terminou). */
  function focusResumeEpisode() {
    var target = resumeTarget();
    var ep = series.flat[target.index];
    var si = 0;
    for (var i = 0; i < series.info.seasons.length; i++) if (series.info.seasons[i].num === ep.season) si = i;
    seasonsList.setItems(series.info.seasons, si);
    showSeason(si, series.info.seasons[si].episodes.indexOf(ep));
    setSeriesZone('episodes');
    $('series-resume').textContent = target.label;
  }

  function resumeTarget() {
    var last = -1, lastT = 0;
    for (var i = 0; i < series.flat.length; i++) {
      var pr = progressGet('e:' + series.flat[i].id);
      if (pr && pr.t > lastT) { lastT = pr.t; last = i; }
    }
    if (last < 0) return { index: 0, label: '' };
    var ep = series.flat[last];
    var lastPr = progressGet('e:' + ep.id);
    if (!isWatched(lastPr)) {
      return { index: last, label: (canResume(lastPr) ? 'Continuar: T' : 'Próximo: T') + ep.season + ' E' + ep.num };
    }
    if (last + 1 < series.flat.length) {
      var nx = series.flat[last + 1];
      return { index: last + 1, label: 'Próximo: T' + nx.season + ' E' + nx.num };
    }
    return { index: last, label: 'Você terminou a série' };
  }

  function showSeason(i, epIndex) {
    var s = series.info && series.info.seasons[i];
    if (!s) return;
    seasonsList.selected = i;
    seasonsList.draw();
    $('episodes-title').textContent = s.name;
    episodesList.setItems(s.episodes, epIndex || 0);
  }

  function renderSeriesFav() {
    var on = isFav(series.item);
    var el = $('series-fav');
    el.textContent = on ? '★ Nos favoritos' : '☆ Segure OK ou aperte o botão amarelo para favoritar';
    el.classList.toggle('on', on);
  }

  function setSeriesZone(z) {
    series.zone = z;
    $('col-seasons').classList.toggle('active', z === 'seasons');
    $('col-episodes').classList.toggle('active', z === 'episodes');
  }

  function playEpisode(ep, fromStart) {
    var pr = progressGet('e:' + ep.id);
    var idx = series.flat.indexOf(ep);
    var next = idx >= 0 && idx + 1 < series.flat.length ? series.flat[idx + 1] : null;
    addHistory(series.item, 'T' + ep.season + ' E' + ep.num);
    openVod({
      title: series.item.name,
      subtitle: 'T' + ep.season + ' E' + ep.num + ' · ' + ep.title,
      url: ep.url || app.source.mediaUrl('series', ep.id, ep.ext),
      key: 'e:' + ep.id,
      startAt: !fromStart && canResume(pr) ? pr.p : 0,
      nextLabel: next ? 'T' + next.season + ' E' + next.num + ' · ' + next.title : null,
      playNext: next ? function () { playEpisode(next, true); } : null,
      back: function () {
        showScreen('series');
        // Posiciona no episódio que acabou de ser visto (pode ter avançado com "próximo").
        var cur = series.flat.filter(function (x) { return 'e:' + x.id === player.vod.key; })[0] || ep;
        var si = 0;
        for (var i = 0; i < series.info.seasons.length; i++) if (series.info.seasons[i].num === cur.season) si = i;
        seasonsList.setItems(series.info.seasons, si);
        showSeason(si, series.info.seasons[si].episodes.indexOf(cur));
        setSeriesZone('episodes');
        $('series-resume').textContent = resumeTarget().label;
      }
    });
  }

  function seriesKey(e) {
    var code = e.keyCode;
    var list = series.zone === 'seasons' ? seasonsList : episodesList;
    var page = list.visibleRows() - 1;
    switch (code) {
      case KEY.UP: list.move(-1); break;
      case KEY.DOWN: list.move(1); break;
      case KEY.CH_UP: list.move(-page); break;
      case KEY.CH_DOWN: list.move(page); break;
      case KEY.LEFT: if (seasonsList.items.length) setSeriesZone('seasons'); break;
      case KEY.RIGHT: if (episodesList.items.length) setSeriesZone('episodes'); break;
      case KEY.ENTER:
      case KEY.PLAY:
        if (list.items.length) list.onActivate(list.current(), list.index);
        break;
      default:
        if (isBack(code)) backToBrowse(series.item); else return;
    }
    e.preventDefault();
  }

  // ================================================================== player

  // Ao vivo: cada canal é tentado em sequência de "modos" até um tocar:
  //   1. HLS no player nativo da TV (mais leve, usa o hardware);
  //   2. MPEG-TS com mpegts.js (lê o .ts e entrega ao <video> via MSE) — o player nativo
  //      da TV não toca .ts direto (teste na TV em 11/12/2026);
  //   3. HLS com hls.js (para playlists que o player nativo recusa);
  //   4. MPEG-TS no player nativo (último recurso).
  // O modo que funcionou fica guardado por canal: na próxima vez ele é tentado primeiro.
  // Filmes/episódios: arquivo (mp4/mkv…) direto no player nativo, com avanço/retrocesso e progresso salvo.

  var MODES = {
    'native:m3u8': { engine: 'native', format: 'm3u8', label: 'HLS (nativo)' },
    'mpegts:ts': { engine: 'mpegts', format: 'ts', label: 'MPEG-TS (mpegts.js)' },
    'hlsjs:m3u8': { engine: 'hlsjs', format: 'm3u8', label: 'HLS (hls.js)' },
    'native:ts': { engine: 'native', format: 'ts', label: 'MPEG-TS (nativo)' }
  };
  var MODE_ORDER = ['native:m3u8', 'mpegts:ts', 'hlsjs:m3u8', 'native:ts'];
  var VOD_MODE = { engine: 'native', format: 'file', label: '' };
  var ATTEMPT_TIMEOUT_MS = 12000;
  var VOD_TIMEOUT_MS = 30000;

  var player = {
    kind: 'live',        // 'live' | 'vod'
    list: [], index: 0, attempts: [], attemptIdx: 0, mode: null, token: 0, lib: null,
    errors: [], failed: false,
    vod: null,           // { title, subtitle, url, key, startAt, nextLabel, playNext, back }
    lastSave: 0, seekTarget: null, seekTimer: null, seekPresses: 0, nextTimer: null, nextLeft: 0,
    startedAt: 0, osdTimer: null, zapTimer: null, watchdog: null, bufferTimer: null
  };

  function hasMpegts() { return typeof mpegts !== 'undefined' && mpegts.isSupported(); }
  function hasHlsJs() { return typeof Hls !== 'undefined' && Hls.isSupported(); }

  function initPlayer() {
    var v = $('video');
    v.addEventListener('playing', function () {
      clearTimeout(player.watchdog);
      clearTimeout(player.bufferTimer);
      if (!player.nextTimer) hideStatus();
      if (player.startedAt) {
        var secs = ((Date.now() - player.startedAt) / 1000).toFixed(1).replace('.', ',');
        player.startedAt = 0;
        if (player.kind === 'live') {
          $('osd-info').textContent = player.mode.label + ' · abriu em ' + secs + ' s';
          rememberMode();
        }
        showOsd(4000);
      }
    });
    v.addEventListener('waiting', function () {
      clearTimeout(player.bufferTimer);
      player.bufferTimer = setTimeout(function () {
        if (!player.startedAt && !player.failed && !player.nextTimer) showStatus('Carregando…');
      }, 1200);
    });
    v.addEventListener('loadedmetadata', function () {
      if (player.kind !== 'vod' || !player.vod) return;
      var start = player.vod.startAt;
      if (start > 0 && isFinite(v.duration) && start < v.duration - 10) v.currentTime = start;
      player.vod.startAt = 0;
    });
    v.addEventListener('timeupdate', function () {
      if (player.kind !== 'vod') return;
      if (!$('osd').classList.contains('hidden')) renderVodBar();
      if (Date.now() - player.lastSave > 10000) saveVodProgress();
    });
    v.addEventListener('pause', function () { if (player.kind === 'vod' && app.screen === 'player') { saveVodProgress(); showOsd(0); } });
    v.addEventListener('play', function () { if (player.kind === 'vod' && app.screen === 'player') showOsd(3000); });
    v.addEventListener('ended', function () { if (player.kind === 'vod') onVodEnded(); });
    // Erros do <video> só contam no modo nativo; mpegts.js e hls.js avisam pelos próprios eventos.
    v.addEventListener('error', function () {
      if (!player.mode || player.mode.engine !== 'native' || !v.error) return;
      if (player.kind === 'vod') vodFailed(videoErrorText(v.error.code));
      else attemptFailed(player.token, videoErrorText(v.error.code));
    });
    document.addEventListener('visibilitychange', function () {
      if (app.screen !== 'player') return;
      if (document.hidden) { saveVodProgress(); v.pause(); }
      else v.play().catch(function () {});
    });
  }

  function videoErrorText(code) {
    switch (code) {
      case 1: return 'interrompido';
      case 2: return 'erro de rede';
      case 3: return 'erro ao decodificar';
      case 4: return 'formato não suportado';
      default: return 'erro ' + code;
    }
  }

  // ------------------------------------------------------------------ ao vivo

  function modeMemory() { return loadStore().modes || {}; }

  function rememberMode() {
    var ch = player.list[player.index];
    if (app.isDemo || ch.url) return;
    var m = modeMemory();
    var key = player.mode.engine + ':' + player.mode.format;
    if (m[ch.id] === key) return;
    m[ch.id] = key;
    saveStore({ modes: m });
  }

  function attemptsFor(ch) {
    var keys;
    if (ch.url) {
      keys = /\.m3u8(\?|$)/i.test(ch.url) ? ['native:m3u8', 'hlsjs:m3u8'] : ['native:m3u8'];
    } else {
      var allowed = (app.account && app.account.formats) || [];
      keys = MODE_ORDER.filter(function (k) {
        return !allowed.length || allowed.indexOf(MODES[k].format) >= 0;
      });
      var known = modeMemory()[ch.id];
      if (known && keys.indexOf(known) > 0) {
        keys.splice(keys.indexOf(known), 1);
        keys.unshift(known);
      }
    }
    return keys.filter(function (k) {
      if (MODES[k].engine === 'mpegts') return hasMpegts();
      if (MODES[k].engine === 'hlsjs') return hasHlsJs();
      return true;
    }).map(function (k) { return MODES[k]; });
  }

  function openLive(list, index) {
    player.kind = 'live';
    player.list = list;
    player.index = index;
    $('osd').classList.remove('vod');
    showScreen('player');
    startChannel();
  }

  function startChannel() {
    var ch = player.list[player.index];
    player.attempts = attemptsFor(ch);
    player.attemptIdx = 0;
    player.errors = [];
    player.failed = false;
    player.startedAt = Date.now();
    addHistory(ch);
    $('osd-num').textContent = ch.num != null ? ch.num : '';
    $('osd-name').textContent = (isFav(ch) ? '★ ' : '') + ch.name;
    showOsd(0);
    showStatus('Abrindo…');
    runAttempt();
  }

  function runAttempt() {
    var v = $('video');
    var ch = player.list[player.index];
    var mode = player.attempts[player.attemptIdx];
    var token = ++player.token;
    teardown();
    player.mode = mode;
    $('osd-info').textContent = mode.label;
    var url = ch.url || app.source.mediaUrl('live', ch.id, mode.format);
    var fail = function (why) { attemptFailed(token, why); };

    if (mode.engine === 'mpegts') {
      var mp = mpegts.createPlayer({ type: 'mpegts', isLive: true, url: url }, {
        enableWorker: false,
        lazyLoad: false,
        liveBufferLatencyChasing: true,
        liveBufferLatencyMaxLatency: 6,
        liveBufferLatencyMinRemain: 1.5
      });
      player.lib = { kind: 'mpegts', obj: mp };
      mp.on(mpegts.Events.ERROR, function (type, detail) { fail(String(detail || type)); });
      mp.attachMediaElement(v);
      mp.load();
      safePlay(v);
    } else if (mode.engine === 'hlsjs') {
      var h = new Hls({ enableWorker: true, lowLatencyMode: false, maxBufferLength: 20 });
      player.lib = { kind: 'hlsjs', obj: h };
      h.on(Hls.Events.MANIFEST_PARSED, function () { safePlay(v); });
      h.on(Hls.Events.ERROR, function (evt, data) { if (data && data.fatal) fail(String(data.details || data.type)); });
      h.loadSource(url);
      h.attachMedia(v);
    } else {
      v.src = url;
      v.load();
      safePlay(v);
    }
    player.watchdog = setTimeout(function () { fail('sem resposta em ' + (ATTEMPT_TIMEOUT_MS / 1000) + ' s'); }, ATTEMPT_TIMEOUT_MS);
  }

  function safePlay(v) {
    var p = v.play();
    if (p && p.catch) p.catch(function () {});
  }

  function attemptFailed(token, why) {
    if (app.screen !== 'player' || token !== player.token || player.failed) return;
    clearTimeout(player.watchdog);
    player.errors.push(player.mode.label + ': ' + why);
    player.attemptIdx++;
    if (player.attemptIdx < player.attempts.length) {
      showStatus('Tentando outro modo… (' + (player.attemptIdx + 1) + '/' + player.attempts.length + ')');
      runAttempt();
      return;
    }
    player.token++;
    teardown();
    player.startedAt = 0;
    player.failed = true;
    clearTimeout(player.bufferTimer);
    showStatus('Não foi possível abrir este canal nesta TV.<br><span class="muted">' +
      esc(player.errors.join(' · ')) + '<br>▲ ▼ troca de canal · Voltar sai.</span>', true);
  }

  function zap(delta) {
    if (!player.list.length) return;
    player.index = (player.index + delta + player.list.length) % player.list.length;
    var ch = player.list[player.index];
    $('osd-num').textContent = ch.num != null ? ch.num : '';
    $('osd-name').textContent = ch.name;
    $('osd-info').textContent = '';
    showOsd(0);
    // Espera o usuário parar de apertar antes de abrir (troca rápida de vários canais).
    clearTimeout(player.zapTimer);
    clearTimeout(player.watchdog);
    player.token++;
    player.zapTimer = setTimeout(startChannel, 450);
  }

  // ------------------------------------------------------------------ filmes e episódios

  function openVod(opts) {
    player.kind = 'vod';
    player.vod = opts;
    player.failed = false;
    player.seekTarget = null;
    cancelNext();
    $('osd').classList.add('vod');
    $('osd-num').textContent = '';
    $('osd-name').textContent = opts.title;
    $('osd-info').textContent = opts.subtitle || '';
    showScreen('player');
    var v = $('video');
    player.token++;
    teardown();
    player.mode = VOD_MODE;
    player.startedAt = Date.now();
    player.lastSave = Date.now();
    showOsd(0);
    renderVodBar();
    showStatus(opts.startAt > 0 ? 'Continuando de ' + fmtTime(opts.startAt) + '…' : 'Abrindo…');
    v.src = opts.url;
    v.load();
    safePlay(v);
    player.watchdog = setTimeout(function () { vodFailed('sem resposta em ' + (VOD_TIMEOUT_MS / 1000) + ' s'); }, VOD_TIMEOUT_MS);
  }

  function vodFailed(why) {
    if (app.screen !== 'player' || player.kind !== 'vod' || player.failed) return;
    clearTimeout(player.watchdog);
    player.failed = true;
    player.startedAt = 0;
    showStatus('Não foi possível abrir este vídeo nesta TV.<br><span class="muted">' + esc(why) +
      '. O formato do arquivo pode não ser suportado ou o servidor está fora do ar. Voltar sai.</span>', true);
  }

  function saveVodProgress() {
    var v = $('video');
    if (player.kind !== 'vod' || !player.vod || player.failed) return;
    if (!isFinite(v.duration) || v.duration <= 0 || v.currentTime <= 0) return;
    player.lastSave = Date.now();
    progressSet(player.vod.key, v.currentTime, v.duration);
  }

  function renderVodBar() {
    var v = $('video');
    var dur = isFinite(v.duration) ? v.duration : 0;
    var pos = player.seekTarget != null ? player.seekTarget : v.currentTime;
    $('osd-fill').style.width = dur ? (clamp(pos / dur, 0, 1) * 100).toFixed(2) + '%' : '0';
    $('osd-time').textContent = fmtTime(pos) + (dur ? ' / ' + fmtTime(dur) : '') +
      (v.paused && !player.startedAt ? '   ❚❚ pausado' : '');
  }

  /** Avança/volta. Apertar várias vezes seguidas acelera (10 s → 30 s → 60 s) e só aplica ao parar. */
  function seek(direction) {
    var v = $('video');
    if (!isFinite(v.duration) || v.duration <= 0) return;
    player.seekPresses++;
    var step = player.seekPresses > 8 ? 60 : (player.seekPresses > 3 ? 30 : 10);
    var base = player.seekTarget != null ? player.seekTarget : v.currentTime;
    player.seekTarget = clamp(base + direction * step, 0, v.duration - 2);
    showOsd(0);
    renderVodBar();
    clearTimeout(player.seekTimer);
    player.seekTimer = setTimeout(function () {
      v.currentTime = player.seekTarget;
      player.seekTarget = null;
      player.seekPresses = 0;
      saveVodProgress();
      if (!v.paused) showOsd(3000);
    }, 700);
  }

  function togglePause() {
    var v = $('video');
    if (player.nextTimer) { startNextNow(); return; }
    if (v.paused) safePlay(v); else v.pause();
    showOsd(v.paused ? 0 : 3000);
    renderVodBar();
  }

  function onVodEnded() {
    var v = $('video');
    if (isFinite(v.duration)) progressSet(player.vod.key, v.duration, v.duration);
    if (!player.vod.playNext) {
      showStatus('Fim.<br><span class="muted">Voltar sai.</span>');
      return;
    }
    player.nextLeft = 10;
    renderNextCountdown();
    player.nextTimer = setInterval(function () {
      player.nextLeft--;
      if (player.nextLeft <= 0) startNextNow(); else renderNextCountdown();
    }, 1000);
  }

  function renderNextCountdown() {
    showStatus('Próximo episódio: ' + esc(player.vod.nextLabel) + '<br><span class="muted">começa em ' +
      player.nextLeft + ' s · OK assistir agora · Voltar sai</span>');
  }

  function cancelNext() {
    if (player.nextTimer) { clearInterval(player.nextTimer); player.nextTimer = null; }
  }

  function startNextNow() {
    var go = player.vod && player.vod.playNext;
    cancelNext();
    if (go) go();
  }

  // ------------------------------------------------------------------ comum

  /** Para o que estiver tocando (biblioteca e/ou <video>), sem mexer na tela. */
  function teardown() {
    var v = $('video');
    clearTimeout(player.watchdog);
    var lib = player.lib;
    player.lib = null;
    player.mode = null;
    if (lib) {
      try {
        if (lib.kind === 'mpegts') {
          lib.obj.pause();
          lib.obj.unload();
          lib.obj.detachMediaElement();
          lib.obj.destroy();
        } else {
          lib.obj.destroy();
        }
      } catch (e) { /* já destruído */ }
    }
    v.pause();
    v.removeAttribute('src');
    v.load();
  }

  function stopPlayback() {
    if (player.kind === 'vod') saveVodProgress();
    player.token++;
    cancelNext();
    clearTimeout(player.zapTimer);
    clearTimeout(player.bufferTimer);
    clearTimeout(player.seekTimer);
    player.seekTarget = null;
    player.seekPresses = 0;
    teardown();
    hideStatus();
    $('osd').classList.add('hidden');
  }

  function showOsd(ms) {
    $('osd').classList.remove('hidden');
    if (player.kind === 'vod') renderVodBar();
    clearTimeout(player.osdTimer);
    if (ms) player.osdTimer = setTimeout(function () { $('osd').classList.add('hidden'); }, ms);
  }

  function showStatus(html, isError) {
    var el = $('player-status');
    el.innerHTML = html;
    el.classList.toggle('error', !!isError);
    el.classList.remove('hidden');
  }
  function hideStatus() { $('player-status').classList.add('hidden'); }

  function playerKey(e) {
    var code = e.keyCode;
    if (player.kind === 'live') {
      if (code === KEY.UP || code === KEY.CH_UP) zap(-1);
      else if (code === KEY.DOWN || code === KEY.CH_DOWN) zap(1);
      else if (code === KEY.ENTER) showOsd(5000);
      else if (isBack(code) || code === KEY.STOP) {
        stopPlayback();
        showScreen('browse');
        var ch = player.list[player.index];
        refreshItems(ch);
        if (!isLibSection(app.section)) {
          var at = indexByKey(items.items, ch);
          if (at >= 0) items.setIndex(at);
        }
        setZone(items.items.length ? 'items' : 'cats');
      } else return;
    } else {
      if (code === KEY.ENTER || code === KEY.PLAY_PAUSE || code === KEY.PLAY || code === KEY.PAUSE) togglePause();
      else if (code === KEY.LEFT || code === KEY.RW) seek(-1);
      else if (code === KEY.RIGHT || code === KEY.FF) seek(1);
      else if (code === KEY.UP || code === KEY.DOWN) showOsd(4000);
      else if (code === KEY.CH_DOWN && player.vod.playNext) startNextNow();
      else if (isBack(code) || code === KEY.STOP) {
        var back = player.vod.back;
        stopPlayback();
        back();
      } else return;
    }
    e.preventDefault();
  }

  // ================================================================== início

  function dispatchKey(e) {
    if (app.screen === 'setup') setupKey(e);
    else if (app.screen === 'browse') browseKey(e);
    else if (app.screen === 'detail') detailKey(e);
    else if (app.screen === 'series') seriesKey(e);
    else if (app.screen === 'player') playerKey(e);
  }

  // Favoritar: segurar OK (o Magic Remote não tem botões coloridos) ou botão amarelo/qualquer colorido.
  var LONG_PRESS_MS = 700;
  var press = { timer: null, down: false };

  /** O que seria favoritado agora (null onde não se aplica). */
  function favTarget(forLongPress) {
    if (app.screen === 'browse' && app.zone === 'items') return items.current();
    if (app.screen === 'series') return series.item;
    if (app.screen === 'player' && player.kind === 'live' && player.list) return player.list[player.index];
    if (app.screen === 'detail' && !forLongPress) return detail.item;
    return null;
  }

  function favNow(it) {
    toggleFav(it);
    if (app.screen === 'browse') {
      if (app.section === 'favs') renderLibrary(items.index); else items.draw();
    } else if (app.screen === 'series') {
      renderSeriesFav();
    } else if (app.screen === 'detail') {
      renderDetailButtons();
    } else if (app.screen === 'player') {
      $('osd-name').textContent = (isFav(it) ? '★ ' : '') + it.name;
      showOsd(4000);
    }
  }

  function isColorKey(code) { return code >= KEY.RED && code <= KEY.BLUE; }

  document.addEventListener('keydown', function (e) {
    var code = e.keyCode;
    if (isColorKey(code)) {
      var t = favTarget(false);
      if (t) { favNow(t); e.preventDefault(); }
      return;
    }
    if (code === KEY.ENTER && favTarget(true)) {
      e.preventDefault();
      if (e.repeat && press.down) return;   // repetição da tecla segurada
      clearTimeout(press.timer);
      press.down = true;
      press.timer = setTimeout(function () {
        press.timer = null;
        var t2 = favTarget(true);
        if (t2) favNow(t2);
      }, LONG_PRESS_MS);
      return;
    }
    dispatchKey(e);
  });

  // Toque curto no OK: age ao soltar (para dar tempo de saber se é "segurar").
  document.addEventListener('keyup', function (e) {
    if (e.keyCode !== KEY.ENTER || !press.down) return;
    press.down = false;
    if (press.timer) {
      clearTimeout(press.timer);
      press.timer = null;
      dispatchKey({ keyCode: KEY.ENTER, preventDefault: function () {} });
    }
  });

  initSetup();
  initBrowse();
  initSeries();
  initPlayer();

  // Com assinatura salva, entra direto (como um app de TV deve fazer).
  var saved = loadStore().creds;
  if (saved && saved.server && saved.username) {
    showScreen('browse');
    setMsg('items-msg', 'Conectando…');
    var x = new Xtream(saved);
    x.login().then(function (acc) { enterBrowse(x, acc, false); }, function (err) {
      showSetup(err.message, true);
    });
  } else {
    showSetup('');
  }
})();
