import { describe, expect, it, vi } from "vitest";

const navigatorLock = vi.fn();
vi.mock("@supabase/supabase-js", () => ({ createClient: () => ({}), navigatorLock }));
vi.stubGlobal("location", { hash: "" });
const { sessionLock } = await import("./supabase");

describe("sessionLock", () => {
  it("no espera para siempre: -1 pasa a 5 s", async () => {
    navigatorLock.mockImplementationOnce((_n, _t, fn) => fn());
    await sessionLock("l", -1, async () => 1);
    expect(navigatorLock.mock.calls[0][1]).toBe(5000);
  });

  it("si otra pestaña retiene el lock, sigue sin él", async () => {
    navigatorLock.mockRejectedValueOnce(Object.assign(new Error("timeout"), { isAcquireTimeout: true }));
    await expect(sessionLock("l", -1, async () => "ok")).resolves.toBe("ok");
  });

  it("también con el AbortError que tira el navegador al vencer la espera", async () => {
    navigatorLock.mockRejectedValueOnce(Object.assign(new Error("signal is aborted without reason"), { name: "AbortError" }));
    await expect(sessionLock("l", -1, async () => "ok")).resolves.toBe("ok");
  });

  it("otros errores se propagan", async () => {
    navigatorLock.mockRejectedValueOnce(new Error("boom"));
    await expect(sessionLock("l", -1, async () => "ok")).rejects.toThrow("boom");
  });
});
