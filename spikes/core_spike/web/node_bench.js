// Roda o núcleo compilado (core.js) no Node.js e compara com os resultados esperados.
// Uso: node web/node_bench.js
globalThis.self = globalThis; // o código gerado pelo dart2js espera "self" (como no navegador)
const path = require('path');
require(path.join(__dirname, '..', 'build_js', 'core.js'));

(async () => {
  // 1) Chamada simples, como o app webOS faria
  const sample = '#EXTM3U\n#EXTINF:-1 tvg-id="a" group-title="Filmes, Ação",Duro de Matar, Parte 2\nhttp://h.invalid/movie/u/p/9.mkv\n';
  const items = JSON.parse(globalThis.iptvParseM3u(sample));
  console.log('parse simples:', JSON.stringify(items[0]));

  // 2) Desempenho
  for (const n of [100000, 200000]) {
    for (let r = 0; r < 2; r++) {
      const res = JSON.parse(await globalThis.iptvBench(n));
      const mem = process.memoryUsage();
      console.log(JSON.stringify(res), `heapUsed=${(mem.heapUsed / 1048576).toFixed(0)}MB rss=${(mem.rss / 1048576).toFixed(0)}MB`);
    }
  }
})();
