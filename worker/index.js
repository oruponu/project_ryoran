const BROTLI_ASSETS = Object.freeze({
  '/index.side.wasm': 'application/wasm',
  '/index.pck': 'application/octet-stream',
});

const FORWARDED_HEADERS = Object.freeze(['If-None-Match', 'If-Modified-Since']);
const PASSED_ASSET_HEADERS = Object.freeze(['ETag', 'Cache-Control']);

/**
 * @param {!Request} request
 * @return {boolean}
 */
function acceptsBrotli(request) {
  const clientValue = request.cf?.clientAcceptEncoding;
  const value = typeof clientValue === 'string' ?
      clientValue :
      request.headers.get('Accept-Encoding') ?? '';
  return value.split(',').some(
      (coding) => coding.split(';')[0].trim().toLowerCase() === 'br');
}

/**
 * @param {!Headers} headers
 * @return {!Headers}
 */
function withIsolation(headers) {
  headers.set('Cross-Origin-Opener-Policy', 'same-origin');
  headers.set('Cross-Origin-Embedder-Policy', 'require-corp');
  return headers;
}

/**
 * @param {!Response} asset
 * @return {!Headers}
 */
function headersFromAsset(asset) {
  const headers = new Headers();
  for (const name of PASSED_ASSET_HEADERS) {
    const value = asset.headers.get(name);
    if (value !== null) {
      headers.set(name, value);
    }
  }
  headers.set('Vary', 'Accept-Encoding');
  return withIsolation(headers);
}

export const worker = {
  /**
   * @param {!Request} request
   * @param {{ASSETS: {fetch: function(!Request): !Promise<!Response>}}} env
   * @return {!Promise<!Response>}
   */
  async fetch(request, env) {
    const path = new URL(request.url).pathname;
    const contentType = BROTLI_ASSETS[path];
    if (contentType === undefined) {
      return env.ASSETS.fetch(request);
    }

    if (!acceptsBrotli(request)) {
      return new Response(
          null, {status: 406, headers: withIsolation(new Headers())});
    }

    const forwarded = new Headers();
    for (const name of FORWARDED_HEADERS) {
      const value = request.headers.get(name);
      if (value !== null) {
        forwarded.set(name, value);
      }
    }
    const asset = await env.ASSETS.fetch(new Request(
        new URL(path + '.br', request.url),
        {method: request.method, headers: forwarded}));

    if (asset.status === 304) {
      return new Response(
          null, {status: 304, headers: headersFromAsset(asset)});
    }
    if (asset.status !== 200) {
      const response = new Response(asset.body, asset);
      withIsolation(response.headers);
      return response;
    }

    const headers = headersFromAsset(asset);
    headers.set('Content-Type', contentType);
    headers.set('Content-Encoding', 'br');
    return new Response(
        asset.body, {status: 200, headers, encodeBody: 'manual'});
  },
};

export default worker;
