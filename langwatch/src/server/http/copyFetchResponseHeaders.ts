import type { ServerResponse } from "node:http";

/**
 * Copies Fetch API response headers to Node without folding Set-Cookie fields.
 *
 * `Headers.forEach()` combines repeated Set-Cookie fields into one string, while
 * Node expects an array to emit one header field per cookie. Folding them makes
 * browsers process only part of the cookie set (notably leaving auth sessions
 * behind during logout).
 */
export function copyFetchResponseHeaders(
  headers: Headers,
  response: ServerResponse,
): void {
  headers.forEach((value, key) => {
    if (key !== "set-cookie") {
      response.setHeader(key, value);
    }
  });

  const setCookies = headers.getSetCookie();
  if (setCookies.length > 0) {
    response.setHeader("set-cookie", setCookies);
  }
}
