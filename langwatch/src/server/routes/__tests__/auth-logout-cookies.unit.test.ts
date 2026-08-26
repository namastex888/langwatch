/**
 * @vitest-environment node
 */
import { describe, expect, it } from "vitest";

import { app } from "../auth";

const expectedCookieNames = [
  "better-auth.session_token",
  "__Secure-better-auth.session_token",
  "better-auth.session_data",
  "__Secure-better-auth.session_data",
  "better-auth.dont_remember",
  "__Secure-better-auth.dont_remember",
];

describe("GET /api/auth/logout", () => {
  it("expires every Better Auth cookie variant before redirecting", async () => {
    const response = await app.request("/api/auth/logout");

    expect(response.status).toBe(302);
    expect(response.headers.get("location")).toBe("/auth/signin");

    const setCookies = response.headers.getSetCookie();
    expect(setCookies).toHaveLength(expectedCookieNames.length);
    for (const cookieName of expectedCookieNames) {
      expect(setCookies).toContainEqual(
        expect.stringMatching(
          new RegExp(`^${cookieName.replace(".", "\\.")}=; .*Max-Age=0`),
        ),
      );
    }
  });
});
