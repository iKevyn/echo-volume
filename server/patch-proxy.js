// Remove cabeçalhos que fazem o Safari forçar HTTPS no proxy local de login (http://127.0.0.1)
const fs = require('fs');
const f = require.resolve('alexa-cookie2/lib/proxy.js');
let s = fs.readFileSync(f, 'utf8');
const marker = '/* echo-volume-patch */';
if (!s.includes(marker)) {
  s = s.replace('function onProxyRes(proxyRes, req, res) {',
    `function onProxyRes(proxyRes, req, res) {\n        ${marker} if (proxyRes && proxyRes.headers) { for (const h of ['content-security-policy', 'content-security-policy-report-only', 'strict-transport-security']) delete proxyRes.headers[h]; }`);
  if (!s.includes(marker)) { console.error('patch falhou: onProxyRes não encontrado'); process.exit(1); }
  fs.writeFileSync(f, s);
  console.log('proxy patch aplicado');
} else console.log('proxy patch já aplicado');
