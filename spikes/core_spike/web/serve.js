// Servidor local mínimo (só para testes) que serve web/ e build_js/ em http://localhost:8765
const http = require('http');
const fs = require('fs');
const path = require('path');
const root = path.join(__dirname, '..');
const types = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8' };
http.createServer((req, res) => {
  const rel = decodeURIComponent(req.url.split('?')[0]);
  const file = path.normalize(path.join(root, rel === '/' ? 'web/bench.html' : rel));
  const allowed = [path.join(root, 'web'), path.join(root, 'build_js')];
  if (!allowed.some((d) => file.startsWith(d + path.sep)) || !fs.existsSync(file)) {
    res.writeHead(404); res.end('nao encontrado'); return;
  }
  res.writeHead(200, { 'Content-Type': types[path.extname(file)] || 'application/octet-stream' });
  fs.createReadStream(file).pipe(res);
}).listen(8766, '127.0.0.1', () => console.log('servindo em http://localhost:8766'));
