import assert from 'node:assert/strict';
import {test} from 'node:test';

import {worker} from './index.js';

const ORIGIN = 'https://example.com';
const BROWSER_ENCODING = 'gzip, deflate, br, zstd';
const CACHE_CONTROL = 'public, max-age=0, must-revalidate';

/**
 * @param {function(!Request): !Response} makeResponse
 * @return {{requests: !Array<!Request>, env: !Object}}
 */
function fakeAssets(makeResponse) {
  const /** !Array<!Request> */ requests = [];
  return {
    requests,
    env: {
      ASSETS: {
        /**
         * @param {!Request} request
         * @return {!Promise<!Response>}
         */
        async fetch(request) {
          requests.push(request);
          return makeResponse(request);
        },
      },
    },
  };
}

/** @return {!Response} */
function assetOk() {
  return new Response(new Uint8Array([1, 2, 3]), {
    status: 200,
    headers: {'ETag': '"abc"', 'Cache-Control': CACHE_CONTROL},
  });
}

/**
 * @param {string} path
 * @param {!Object<string, string>=} headers
 * @param {!Object=} cf
 * @return {!Request}
 */
function get(path, headers = {}, cf = undefined) {
  const request = new Request(ORIGIN + path, {headers});
  if (cf !== undefined) {
    request.cf = cf;
  }
  return request;
}

/** @param {!Response} response */
function assertIsolationHeaders(response) {
  assert.equal(
      response.headers.get('Cross-Origin-Opener-Policy'), 'same-origin');
  assert.equal(
      response.headers.get('Cross-Origin-Embedder-Policy'), 'require-corp');
}

test('serves side wasm as brotli', async () => {
  const assets = fakeAssets(assetOk);
  const response = await worker.fetch(
      get('/index.side.wasm', {'Accept-Encoding': BROWSER_ENCODING}),
      assets.env);

  assert.equal(assets.requests.length, 1);
  assert.equal(
      new URL(assets.requests[0].url).pathname, '/index.side.wasm.br');
  assert.equal(response.status, 200);
  assert.deepEqual(
      [...new Uint8Array(await response.arrayBuffer())], [1, 2, 3]);
  assert.equal(response.headers.get('Content-Encoding'), 'br');
  assert.equal(response.headers.get('Content-Type'), 'application/wasm');
  assert.equal(response.headers.get('Vary'), 'Accept-Encoding');
  assert.equal(response.headers.get('ETag'), '"abc"');
  assert.equal(response.headers.get('Cache-Control'), CACHE_CONTROL);
  assertIsolationHeaders(response);
});

test('serves pck as brotli', async () => {
  const assets = fakeAssets(assetOk);
  const response = await worker.fetch(
      get('/index.pck', {'Accept-Encoding': BROWSER_ENCODING}), assets.env);

  assert.equal(new URL(assets.requests[0].url).pathname, '/index.pck.br');
  assert.equal(response.status, 200);
  assert.equal(
      response.headers.get('Content-Type'), 'application/octet-stream');
  assert.equal(response.headers.get('Content-Encoding'), 'br');
});

test('forwards only conditional headers', async () => {
  const assets = fakeAssets(assetOk);
  await worker.fetch(
      get('/index.side.wasm', {
        'If-None-Match': '"abc"',
        'If-Modified-Since': 'Mon, 07 Dec 2026 00:00:00 GMT',
        'Range': 'bytes=0-99',
        'Accept-Encoding': 'br',
      }),
      assets.env);

  const forwarded = assets.requests[0].headers;
  assert.equal(forwarded.get('If-None-Match'), '"abc"');
  assert.equal(
      forwarded.get('If-Modified-Since'), 'Mon, 07 Dec 2026 00:00:00 GMT');
  assert.equal(forwarded.get('Range'), null);
  assert.equal(forwarded.get('Accept-Encoding'), null);
});

test('passes 304 through', async () => {
  const assets = fakeAssets(
      () => new Response(null, {
        status: 304,
        headers: {'ETag': '"abc"', 'Cache-Control': CACHE_CONTROL},
      }));
  const response = await worker.fetch(
      get('/index.side.wasm', {
        'Accept-Encoding': BROWSER_ENCODING,
        'If-None-Match': '"abc"',
      }),
      assets.env);

  assert.equal(response.status, 304);
  assert.equal(response.body, null);
  assert.equal(response.headers.get('ETag'), '"abc"');
  assert.equal(response.headers.get('Cache-Control'), CACHE_CONTROL);
  assert.equal(response.headers.get('Vary'), 'Accept-Encoding');
  assert.equal(response.headers.get('Content-Encoding'), null);
  assertIsolationHeaders(response);
});

test('rejects clients without brotli', async () => {
  const cases = [
    {},
    {'Accept-Encoding': 'gzip'},
    {'Accept-Encoding': 'x-br, gzip'},
  ];
  for (const headers of cases) {
    const assets = fakeAssets(assetOk);
    const response =
        await worker.fetch(get('/index.side.wasm', headers), assets.env);

    assert.equal(response.status, 406, JSON.stringify(headers));
    assertIsolationHeaders(response);
    assert.equal(assets.requests.length, 0);
  }
});

test('uses the client\'s original accept-encoding', async () => {
  const rejected = fakeAssets(assetOk);
  const rejectedResponse = await worker.fetch(
      get('/index.side.wasm', {'Accept-Encoding': 'br, gzip'},
          {clientAcceptEncoding: 'gzip'}),
      rejected.env);
  assert.equal(rejectedResponse.status, 406);
  assert.equal(rejected.requests.length, 0);

  const accepted = fakeAssets(assetOk);
  const acceptedResponse = await worker.fetch(
      get('/index.side.wasm', {'Accept-Encoding': 'br, gzip'},
          {clientAcceptEncoding: 'gzip, br'}),
      accepted.env);
  assert.equal(acceptedResponse.status, 200);
});

test('passes asset errors through', async () => {
  const assets = fakeAssets(() => new Response('not found', {status: 404}));
  const response = await worker.fetch(
      get('/index.pck', {'Accept-Encoding': BROWSER_ENCODING}), assets.env);

  assert.equal(response.status, 404);
  assert.equal(response.headers.get('Content-Encoding'), null);
  assertIsolationHeaders(response);
});

test('passes other paths to assets', async () => {
  const page = new Response('<html></html>', {status: 200});
  const assets = fakeAssets(() => page);
  const request = get('/index.html', {'Accept-Encoding': BROWSER_ENCODING});
  const response = await worker.fetch(request, assets.env);

  assert.equal(assets.requests[0], request);
  assert.equal(response, page);
});
