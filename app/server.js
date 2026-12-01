'use strict';
const http = require('http');
const os = require('os');

const VERSION = process.env.APP_VERSION || '0.0.0';
const VARIANT = process.env.UI_VARIANT || 'default';
const FAIL_RATE = parseFloat(process.env.FAIL_RATE || '0');          // share of requests answered with HTTP 500
const BROKEN_HEALTH = process.env.BROKEN_HEALTH === 'true';          // /health never becomes healthy
const READY_DELAY = parseInt(process.env.READY_DELAY || '0', 10);    // seconds until /health becomes healthy
const startedAt = Date.now();

const server = http.createServer((req, res) => {
  if (req.url === '/health') {
    const ready = !BROKEN_HEALTH && (Date.now() - startedAt) / 1000 >= READY_DELAY;
    res.writeHead(ready ? 200 : 503, { 'Content-Type': 'text/plain' });
    return res.end(ready ? 'ok' : 'starting');
  }
  if (Math.random() < FAIL_RATE) {
    res.writeHead(500, { 'Content-Type': 'text/plain' });
    return res.end('error');
  }
  res.writeHead(200, { 'Content-Type': 'text/plain' });
  if (req.url === '/convert') return res.end('converted');   // used by the A/B test (Task 5)
  res.end(`${VERSION} ${os.hostname()} ${VARIANT}`);
});

// graceful shutdown: finish the running requests, then exit (docker stop sends SIGTERM)
process.on('SIGTERM', () => server.close(() => process.exit(0)));

server.listen(8080, () => console.log(`demo-app ${VERSION} listening on 8080`));
