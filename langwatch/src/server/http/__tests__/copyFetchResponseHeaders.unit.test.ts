/**
 * @vitest-environment node
 */
import type { ServerResponse } from "node:http";
import { describe, expect, it, vi } from "vitest";

import { copyFetchResponseHeaders } from "../copyFetchResponseHeaders";

describe("copyFetchResponseHeaders", () => {
  it("preserves multiple Set-Cookie fields when writing to Node", () => {
    const headers = new Headers();
    headers.append("Set-Cookie", "first=; Path=/; Max-Age=0");
    headers.append("Set-Cookie", "second=; Path=/; Max-Age=0");
    headers.set("X-Test", "present");

    const setHeader = vi.fn();
    const response = { setHeader } as unknown as ServerResponse;

    copyFetchResponseHeaders(headers, response);

    expect(setHeader).toHaveBeenCalledWith("x-test", "present");
    expect(setHeader).toHaveBeenCalledWith("set-cookie", [
      "first=; Path=/; Max-Age=0",
      "second=; Path=/; Max-Age=0",
    ]);
    expect(setHeader).not.toHaveBeenCalledWith(
      "set-cookie",
      "first=; Path=/; Max-Age=0, second=; Path=/; Max-Age=0",
    );
  });
});
