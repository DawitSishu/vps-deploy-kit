import { describe, expect, it } from "vitest";

import { GET, buildHealth } from "./route";

describe("health endpoint", () => {
  it("reports ok with the configured version", () => {
    expect(buildHealth({ APP_VERSION: "1.2.3" }, 42.9)).toEqual({
      status: "ok",
      version: "1.2.3",
      uptimeSeconds: 42,
    });
  });

  it("falls back to 'dev' when no version is set", () => {
    expect(buildHealth({}, 0).version).toBe("dev");
  });

  it("serves JSON that must not be cached", async () => {
    const response = GET();

    expect(response.status).toBe(200);
    expect(response.headers.get("cache-control")).toBe("no-store");
    const body = (await response.json()) as { status: string };
    expect(body.status).toBe("ok");
  });
});
