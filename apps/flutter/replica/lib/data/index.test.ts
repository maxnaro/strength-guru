import { v5 as uuidv5 } from "uuid";
import { afterEach, describe, expect, it, vi } from "vitest";

function fakeStorage(oldReplica?: unknown) {
  const values: Record<string, unknown> = oldReplica
    ? { replica: oldReplica }
    : {};
  const writes: Record<string, number> = {};
  let fail = false;
  let version = oldReplica ? 1 : 0;
  let upgradeTransaction: any;
  const db = {
    createObjectStore(name: string) {
      return upgradeTransaction.objectStore(name);
    },
    close() {},
    transaction() {
      const pending: Record<string, unknown> = {};
      let scheduled = false;
      const tx: any = {
        objectStore: (name: string) => ({
          get: () => {
            const req: any = {};
            queueMicrotask(() => {
              req.result = structuredClone(values[name]);
              req.onsuccess?.();
            });
            return req;
          },
          put: (v: unknown) => {
            pending[name] = structuredClone(v);
            if (!scheduled) {
              scheduled = true;
              queueMicrotask(() => {
                if (fail) {
                  fail = false;
                  tx.error = new Error("quota exceeded");
                  tx.onabort?.();
                  return;
                }
                for (const [key, item] of Object.entries(pending)) {
                  values[key] = item;
                  writes[key] = (writes[key] || 0) + 1;
                }
                tx.oncomplete?.();
              });
            }
          },
        }),
      };
      return tx;
    },
  };
  return {
    writes,
    failNextWrite: () => {
      fail = true;
    },
    open: () => {
      const req: any = { result: db };
      queueMicrotask(() => {
        upgradeTransaction = db.transaction();
        req.transaction = upgradeTransaction;
        if (version < 2) req.onupgradeneeded?.({ oldVersion: version });
        version = 2;
        queueMicrotask(() => queueMicrotask(() => req.onsuccess?.()));
      });
      return req;
    },
  };
}
function fakeLocks() {
  const held = new Map<string, Promise<unknown>>();
  return {
    request<T>(name: string, fn: () => Promise<T>): Promise<T> {
      const next = (held.get(name) || Promise.resolve())
        .catch(() => {})
        .then(fn);
      held.set(name, next);
      return next;
    },
  };
}

afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllGlobals();
  vi.resetModules();
});

describe("durable online commands", () => {
  function offlineWorkout() {
    vi.useFakeTimers();
    const storage = fakeStorage();
    vi.stubGlobal("indexedDB", storage);
    vi.stubGlobal("BroadcastChannel", undefined);
    vi.stubGlobal("navigator", { locks: fakeLocks() });
    vi.stubGlobal("window", {
      addEventListener() {},
      removeEventListener() {},
    });
    vi.stubGlobal("document", {
      addEventListener() {},
      removeEventListener() {},
      visibilityState: "visible",
    });
    const tables: Record<string, any[]> = Object.fromEntries(
      [
        "mesocycles",
        "exercises",
        "exercise_slots",
        "week_targets",
        "program_days",
        "day_overrides",
        "session_logs",
        "set_entries",
        "settings",
      ].map((k) => [k, []]),
    );
    return { storage, tables };
  }

  it("replays the same offline set operation after losing its acknowledgement", async () => {
    const { tables } = offlineWorkout();
    let online = true;
    const attempts: string[] = [];
    vi.stubGlobal("fetch", async (path: string, options?: RequestInit) => {
      if (!online) throw new Error("offline");
      if (path.startsWith("/api/v1/sync"))
        return Response.json({
          epoch: "dataset",
          cursor: 0,
          snapshot: tables,
          revisions: [],
        });
      const { operationId, payload } = JSON.parse(String(options?.body));
      attempts.push(operationId);
      if (attempts.length === 1) {
        tables.set_entries.push({
          id: "server-set",
          session_id: payload.sessionId,
          slot_id: payload.slotId,
          exercise_id: payload.exerciseId,
          set_index: payload.setIndex,
          weight: payload.weight,
          reps: payload.reps,
          rir: payload.rir,
          done: 1,
        });
        throw new Error("acknowledgement lost");
      }
      return Response.json({ revision: 1, result: null });
    });
    const { training } = await import("./index");
    await training.initialize();
    await training.sync();
    online = false;
    const actual = { weight: 27.5, reps: 9, rir: 1 };
    await training.command("upsertSetEntry", {
      sessionId: "session",
      slotId: "slot",
      exerciseId: "exercise",
      setIndex: 0,
      done: true,
      ...actual,
    });
    await expect(training.sync()).rejects.toThrow("offline");
    const [queued] = JSON.parse(await training.exportPending());
    online = true;
    await expect(training.sync()).rejects.toThrow("acknowledgement lost");

    vi.resetModules();
    const { training: reopened } = await import("./index");
    await reopened.initialize();
    await reopened.sync();
    expect(attempts).toEqual([queued.id, queued.id]);
    expect(JSON.parse(await reopened.exportPending())).toEqual([]);
    reopened.subscribe(({ tables, pending }) => {
      expect(pending).toBe(0);
      expect(tables.set_entries).toEqual([
        expect.objectContaining({ id: "server-set", ...actual }),
      ]);
    });
  });

  it("saves offline edits without rewriting the canonical snapshot and rolls back failures", async () => {
    const { storage, tables } = offlineWorkout();
    let online = true;
    vi.stubGlobal("fetch", async () => {
      if (!online) throw new Error("offline");
      return Response.json({
        epoch: "dataset",
        cursor: 0,
        snapshot: tables,
        revisions: [],
      });
    });
    const { training } = await import("./index");
    let state: any;
    training.subscribe((s) => {
      state = s;
    });
    await training.initialize();
    await training.sync();
    const before = storage.writes.canonical;
    online = false;
    await training.command("getOrCreateSessionLog", {
      mesoId: "meso",
      weekIdx: 0,
      dayIdx: 0,
    });
    const pendingView = state.tables;
    await training.sync().catch(() => {});
    expect(state.tables).toBe(pendingView);
    expect(storage.writes.canonical).toBe(before);
    expect(state.tables.session_logs).toHaveLength(1);
    storage.failNextWrite();
    await expect(
      training.command("getOrCreateSessionLog", {
        mesoId: "meso",
        weekIdx: 0,
        dayIdx: 1,
      }),
    ).rejects.toThrow("quota exceeded");
    expect(state.tables.session_logs).toHaveLength(1);
    expect(JSON.parse(await training.exportPending())).toHaveLength(1);
  });

  it("migrates a v1 replica into the split stores without losing pending edits", async () => {
    vi.useFakeTimers();
    const tables: Record<string, any[]> = Object.fromEntries(
      [
        "mesocycles",
        "exercises",
        "exercise_slots",
        "week_targets",
        "program_days",
        "day_overrides",
        "session_logs",
        "set_entries",
        "settings",
      ].map((k) => [k, []]),
    );
    tables.mesocycles = [{ id: "old", name: "Kept" }];
    const body = {
      operationId: "queued",
      epoch: "old-epoch",
      type: "getOrCreateSessionLog",
      payload: {
        mesoId: "old",
        weekIdx: 0,
        dayIdx: 0,
        startedAt: "2026-01-01T00:00:00Z",
      },
      expectedRevision: 0,
      expectedProgramRevision: 0,
    };
    vi.stubGlobal(
      "indexedDB",
      fakeStorage({
        epoch: "old-epoch",
        cursor: 3,
        tables,
        revisions: {},
        outbox: [
          {
            id: "queued",
            resource: "session:old:0:0",
            body,
            state: "pending",
            sent: false,
          },
        ],
      }),
    );
    vi.stubGlobal("BroadcastChannel", undefined);
    vi.stubGlobal("navigator", { locks: fakeLocks() });
    vi.stubGlobal("window", { addEventListener() {} });
    vi.stubGlobal("document", {
      addEventListener() {},
      visibilityState: "visible",
    });
    vi.stubGlobal("fetch", async () => {
      throw new Error("offline");
    });
    const { training } = await import("./index");
    let state: any;
    training.subscribe((s) => {
      state = s;
    });
    await training.initialize();
    await training.sync().catch(() => {});
    expect(state.tables.mesocycles[0].name).toBe("Kept");
    expect(state.tables.session_logs).toHaveLength(1);
    expect(JSON.parse(await training.exportPending())[0].id).toBe("queued");
  });

  it("does not expose partially applied pages when a pull fails", async () => {
    vi.useFakeTimers();
    vi.stubGlobal("indexedDB", fakeStorage());
    vi.stubGlobal("BroadcastChannel", undefined);
    vi.stubGlobal("navigator", { locks: fakeLocks() });
    vi.stubGlobal("window", { addEventListener() {} });
    vi.stubGlobal("document", {
      addEventListener() {},
      visibilityState: "visible",
    });
    const tables: Record<string, any[]> = Object.fromEntries(
      [
        "mesocycles",
        "exercises",
        "exercise_slots",
        "week_targets",
        "program_days",
        "day_overrides",
        "session_logs",
        "set_entries",
        "settings",
      ].map((k) => [k, []]),
    );
    tables.mesocycles = [{ id: "meso", name: "Original" }];
    let partial = false;
    vi.stubGlobal("fetch", async (path: string) => {
      if (!partial)
        return Response.json({
          epoch: "dataset",
          cursor: 0,
          snapshot: tables,
          revisions: [],
        });
      if (String(path).includes("cursor=1"))
        throw new Error("page unavailable");
      return Response.json({
        epoch: "dataset",
        cursor: 1,
        hasMore: true,
        changes: [
          {
            table: "mesocycles",
            deleted: 0,
            data: JSON.stringify({ id: "meso", name: "Partial" }),
          },
        ],
      });
    });
    const { training } = await import("./index");
    let state: any;
    training.subscribe((s) => {
      state = s;
    });
    await training.initialize();
    await training.sync();
    partial = true;
    await expect(training.sync()).rejects.toThrow("page unavailable");
    expect(state.tables.mesocycles[0].name).toBe("Original");
  });

  it("invalidates cached tables after another tab saves a new generation", async () => {
    vi.useFakeTimers();
    vi.stubGlobal("indexedDB", fakeStorage());
    vi.stubGlobal("BroadcastChannel", undefined);
    vi.stubGlobal("navigator", { locks: fakeLocks() });
    vi.stubGlobal("window", { addEventListener() {} });
    vi.stubGlobal("document", {
      addEventListener() {},
      visibilityState: "visible",
    });
    const tables: Record<string, any[]> = Object.fromEntries(
      [
        "mesocycles",
        "exercises",
        "exercise_slots",
        "week_targets",
        "program_days",
        "day_overrides",
        "session_logs",
        "set_entries",
        "settings",
      ].map((k) => [k, []]),
    );
    tables.mesocycles = [{ id: "meso", name: "Original" }];
    let online = true;
    vi.stubGlobal("fetch", async () => {
      if (!online) throw new Error("offline");
      return Response.json({
        epoch: "dataset",
        cursor: 0,
        snapshot: tables,
        revisions: [],
      });
    });
    const { training: first } = await import("./index");
    let state: any;
    first.subscribe((s) => {
      state = s;
    });
    await first.initialize();
    await first.sync();
    vi.resetModules();
    const { training: second } = await import("./index");
    await second.initialize();
    await second.sync();
    tables.mesocycles = [{ id: "meso", name: "Updated" }];
    await second.sync();
    online = false;
    await first.command("getOrCreateSessionLog", {
      mesoId: "meso",
      weekIdx: 0,
      dayIdx: 0,
    });
    expect(state.tables.mesocycles[0].name).toBe("Updated");
    await first.sync().catch(() => {});
  });

  it("recovers the same result after a lost acknowledgement without applying twice", async () => {
    vi.useFakeTimers();
    vi.stubGlobal("indexedDB", fakeStorage());
    vi.stubGlobal("BroadcastChannel", undefined);
    vi.stubGlobal("navigator", { locks: fakeLocks() });
    vi.stubGlobal("window", { addEventListener() {} });
    vi.stubGlobal("document", {
      addEventListener() {},
      visibilityState: "visible",
    });
    const tables: Record<string, any[]> = Object.fromEntries(
      [
        "mesocycles",
        "exercises",
        "exercise_slots",
        "week_targets",
        "program_days",
        "day_overrides",
        "session_logs",
        "set_entries",
        "settings",
      ].map((k) => [k, []]),
    );
    let count = 0,
      lose = true;
    const results = new Map<string, unknown>();
    vi.stubGlobal("fetch", async (path: string, options?: RequestInit) => {
      if (String(path).startsWith("/api/v1/sync"))
        return Response.json({
          epoch: "dataset",
          cursor: 0,
          snapshot: tables,
          revisions: [],
        });
      const body = JSON.parse(String(options?.body));
      if (!results.has(body.operationId)) {
        count++;
        results.set(body.operationId, { id: `created-${count}` });
      }
      if (lose) {
        lose = false;
        throw new Error("acknowledgement lost");
      }
      return Response.json({
        result: results.get(body.operationId),
        resource: "program",
        revision: count,
      });
    });
    const { training } = await import("./index");
    await training.initialize();
    await training.sync();
    await expect(
      training.command("createMeso", {
        name: "Block",
        settings: { b: 2, a: 1 },
      }),
    ).rejects.toThrow("acknowledgement lost");
    vi.resetModules();
    const { training: reopened } = await import("./index");
    await reopened.initialize();
    await reopened.sync();
    expect(
      await reopened.command("createMeso", {
        settings: { a: 1, b: 2 },
        name: "Block",
      }),
    ).toEqual({ id: "created-1" });
    expect(count).toBe(1);
    expect(
      await reopened.command("createMeso", {
        name: "Block",
        settings: { a: 1, b: 2 },
      }),
    ).toEqual({ id: "created-2" });
    expect(count).toBe(2);
  });

  function settingServer(tables: Record<string, any[]>) {
    const revisions: Record<string, number> = {
      program: 7,
      "setting:rest_sound": 3,
    };
    const posted: any[] = [];
    const accepted = new Map<string, unknown>();
    const store = (key: string, value: string) => {
      const resource = /^(rest_|exercise_kind:|exercise_note:)/.test(key)
        ? `setting:${key}`
        : "program";
      revisions[resource] = (revisions[resource] || 0) + 1;
      tables.settings = [
        ...tables.settings.filter((row) => row.key !== key),
        { key, value },
      ];
      return { result: null, resource, revision: revisions[resource] };
    };
    const server = { posted, loseAcknowledgement: false, store };
    vi.stubGlobal("fetch", async (path: string, options?: RequestInit) => {
      if (path.startsWith("/api/v1/sync"))
        return Response.json({
          epoch: "dataset",
          cursor: 0,
          snapshot: tables,
          revisions: Object.entries(revisions).map(([resource, revision]) => ({
            resource,
            revision,
          })),
        });
      const body = JSON.parse(String(options?.body));
      posted.push(body);
      const { key, value } = body.payload;
      const resource = /^(rest_|exercise_kind:|exercise_note:)/.test(key)
        ? `setting:${key}`
        : "program";
      if (!accepted.has(body.operationId)) {
        if (body.expectedRevision !== (revisions[resource] || 0))
          return Response.json(
            { code: "conflict", message: "conflict" },
            { status: 409 },
          );
        accepted.set(body.operationId, store(key, value));
      }
      if (server.loseAcknowledgement) {
        server.loseAcknowledgement = false;
        throw new Error("acknowledgement lost");
      }
      return Response.json(accepted.get(body.operationId));
    });
    return server;
  }

  it("shows a workout group while offline and sends it once", async () => {
    const { tables } = offlineWorkout();
    const planned = {
      key: "supersets:meso:0",
      value: JSON.stringify([["a", "b"]]),
    };
    tables.settings = [planned];
    const key = "workout_supersets:meso:1:0";
    let online = true;
    const posted: any[] = [];
    vi.stubGlobal("fetch", async (path: string, options?: RequestInit) => {
      if (!online) throw new Error("offline");
      if (path.startsWith("/api/v1/sync"))
        return Response.json({
          epoch: "dataset",
          cursor: 0,
          snapshot: tables,
          revisions: [{ resource: "program", revision: 7 }],
        });
      const body = JSON.parse(String(options?.body));
      posted.push(body);
      const { groups } = body.payload;
      tables.settings = groups
        ? [planned, { key, value: JSON.stringify(groups) }]
        : [planned];
      return Response.json({
        result: null,
        resource: key,
        revision: posted.length,
      });
    });
    const { training } = await import("./index");
    let shown: any[] = [];
    training.subscribe((state) => {
      shown = state.tables.settings;
    });
    await training.initialize();
    await training.sync();
    online = false;
    const day = { mesoId: "meso", weekIdx: 1, dayIdx: 0 };
    await training.command("setWorkoutSupersets", {
      ...day,
      groups: [["a", "c"]],
    });
    expect(shown).toEqual([planned, { key, value: '[["a","c"]]' }]);
    await training.command("setWorkoutSupersets", { ...day, groups: null });
    expect(shown).toEqual([planned]);
    await training.sync().catch(() => {});
    online = true;
    await training.sync();
    expect(
      posted.map((body) => [
        body.payload.groups,
        body.expectedRevision,
        body.expectedProgramRevision,
      ]),
    ).toEqual([
      [[["a", "c"]], 0, 7],
      [null, 1, 7],
    ]);
    expect(shown).toEqual([planned]);
  });

  it("sends rest settings and exercise kinds with their own revision", async () => {
    const { tables } = offlineWorkout();
    const { posted } = settingServer(tables);
    const { training } = await import("./index");
    await training.initialize();
    await training.sync();
    for (const key of [
      "rest_sound",
      "rest_sound",
      "exercise_kind:squat",
      "plain_setting",
      "restful",
    ])
      await expect(
        training.command("setSetting", { key, value: "on" }),
      ).resolves.toBeNull();
    expect(
      posted.map(({ payload, expectedRevision }) => [
        payload.key,
        expectedRevision,
      ]),
    ).toEqual([
      ["rest_sound", 3],
      ["rest_sound", 4],
      ["exercise_kind:squat", 0],
      ["plain_setting", 7],
      ["restful", 8],
    ]);
    expect(JSON.parse(await training.exportPending())).toEqual([]);
  });

  it("confirms a rest setting after its acknowledgement was lost", async () => {
    const { tables } = offlineWorkout();
    const server = settingServer(tables);
    const { training } = await import("./index");
    await training.initialize();
    await training.sync();
    server.loseAcknowledgement = true;
    const setting = { key: "rest_sound", value: "on" };
    await expect(training.command("setSetting", setting)).rejects.toThrow(
      "acknowledgement lost",
    );
    await expect(
      training.command("setSetting", setting),
    ).resolves.toBeNull();
    expect(server.posted).toHaveLength(2);
    expect(server.posted[1]).toEqual(server.posted[0]);
    expect(JSON.parse(await training.exportPending())).toEqual([]);
  });

  describe.each(["rest_sound", "plain_setting"])(
    "a saved result for %s",
    (key) => {
      async function lostReply() {
        const { tables } = offlineWorkout();
        const server = settingServer(tables);
        const { training } = await import("./index");
        const set = (value: string) =>
          training.command("setSetting", { key, value });
        const pending = async () =>
          JSON.parse(await training.exportPending()).map(
            (row: any) => row.body.payload,
          );
        await training.initialize();
        await training.sync();
        server.loseAcknowledgement = true;
        await expect(set("on")).rejects.toThrow("acknowledgement lost");
        return { tables, server, training, set, pending };
      }

      it("is replaced once the setting has changed", async () => {
        const { tables, server, set, pending } = await lostReply();
        await set("off");
        expect(await pending()).toEqual([{ key, value: "on" }]);
        await set("on");
        expect(tables.settings).toEqual([{ key, value: "on" }]);
        expect(server.posted.map((body) => body.payload.value)).toEqual([
          "on",
          "on",
          "off",
          "on",
        ]);
        expect(await pending()).toEqual([]);
      });

      it("is replaced when another device changed the setting", async () => {
        const { tables, server, training, set, pending } = await lostReply();
        await training.sync();
        server.store(key, "off");
        await set("on");
        expect(tables.settings).toEqual([{ key, value: "on" }]);
        expect(server.posted).toHaveLength(3);
        expect(await pending()).toEqual([]);
      });

      it("confirms a repeated call while the setting is unchanged", async () => {
        const { server, training, set, pending } = await lostReply();
        await training.sync();
        await set("on");
        expect(server.posted).toHaveLength(2);
        expect(server.posted[1]).toEqual(server.posted[0]);
        expect(await pending()).toEqual([]);
      });

      it("stays when a different setting is sent", async () => {
        const { server, training, set, pending } = await lostReply();
        await training.sync();
        server.store(key, "off");
        await training.command("setSetting", {
          key: "exercise_kind:squat",
          value: "compound",
        });
        expect(await pending()).toEqual([{ key, value: "on" }]);
        await set("on");
        expect(await pending()).toEqual([]);
      });
    },
  );

  it("clears a definite restore rejection and permits local logging", async () => {
    vi.useFakeTimers();
    vi.stubGlobal("indexedDB", fakeStorage());
    vi.stubGlobal("BroadcastChannel", undefined);
    vi.stubGlobal("navigator", { locks: fakeLocks() });
    vi.stubGlobal("window", { addEventListener() {} });
    vi.stubGlobal("document", {
      addEventListener() {},
      visibilityState: "visible",
    });
    const tables: Record<string, any[]> = Object.fromEntries(
      [
        "mesocycles",
        "exercises",
        "exercise_slots",
        "week_targets",
        "program_days",
        "day_overrides",
        "session_logs",
        "set_entries",
        "settings",
      ].map((k) => [k, []]),
    );
    vi.stubGlobal("fetch", async (path: string) =>
      String(path).startsWith("/api/v1/sync")
        ? Response.json({
            epoch: "dataset",
            cursor: 0,
            snapshot: tables,
            revisions: [],
          })
        : Response.json(
            { code: "expired_import", message: "Select the backup again." },
            { status: 400 },
          ),
    );
    const { training } = await import("./index");
    await training.initialize();
    await training.sync();
    await expect(training.restore("expired")).rejects.toThrow(
      "Select the backup again.",
    );
    const session = await training.command("getOrCreateSessionLog", {
      mesoId: "meso",
      weekIdx: 0,
      dayIdx: 0,
    });
    expect(session.id).toBeTruthy();
    await training.sync();
  });

  it("retains an old result for review rather than confirming it after restore", async () => {
    vi.useFakeTimers();
    vi.stubGlobal("indexedDB", fakeStorage());
    vi.stubGlobal("BroadcastChannel", undefined);
    vi.stubGlobal("navigator", { locks: fakeLocks() });
    vi.stubGlobal("window", { addEventListener() {} });
    vi.stubGlobal("document", {
      addEventListener() {},
      visibilityState: "visible",
    });
    const tables: Record<string, any[]> = Object.fromEntries(
      [
        "mesocycles",
        "exercises",
        "exercise_slots",
        "week_targets",
        "program_days",
        "day_overrides",
        "session_logs",
        "set_entries",
        "settings",
      ].map((k) => [k, []]),
    );
    let epoch = "original",
      count = 0,
      lose = true;
    const operations = new Map<string, unknown>();
    vi.stubGlobal("fetch", async (path: string, options?: RequestInit) => {
      if (String(path).startsWith("/api/v1/sync"))
        return Response.json({
          epoch,
          cursor: 0,
          snapshot: tables,
          revisions: [],
        });
      const body = JSON.parse(String(options?.body));
      if (!operations.has(body.operationId)) {
        count++;
        operations.set(body.operationId, { id: `created-${count}` });
      }
      if (lose) {
        lose = false;
        throw new Error("acknowledgement lost");
      }
      return Response.json({
        result: operations.get(body.operationId),
        resource: "program",
        revision: count,
      });
    });
    const { training } = await import("./index");
    let state: any;
    training.subscribe((s) => {
      state = s;
    });
    await training.initialize();
    await training.sync();
    await expect(
      training.command("createMeso", { name: "Block" }),
    ).rejects.toThrow("acknowledgement lost");
    await training.sync();
    await expect(training.restore("token")).rejects.toThrow(
      "unconfirmed results",
    );
    epoch = "restored";
    await training.sync();
    await expect(
      training.command("createMeso", { name: "Block" }),
    ).rejects.toThrow("different server dataset");
    expect(count).toBe(1);
    expect(state.conflicts).toHaveLength(1);
    expect(state.conflicts[0].code).toBe("dataset_changed");
    const exported = JSON.parse(await training.exportPending());
    expect(exported[0].body.epoch).toBe("original");
    expect(exported[0].result).toEqual({ id: "created-1" });
    await training.discard(state.conflicts[0].id);
    expect(await training.command("createMeso", { name: "Block" })).toEqual({
      id: "created-2",
    });
  });

  it.each(["acceptDeload", "undoDeload"])(
    "does not keep a refused %s as a pending change",
    async (type) => {
      const { tables } = offlineWorkout();
      vi.stubGlobal("fetch", async (path: string) =>
        path.startsWith("/api/v1/sync")
          ? Response.json({
              epoch: "dataset",
              cursor: 0,
              snapshot: tables,
              revisions: [],
            })
          : Response.json(
              { code: "stale_deload", message: "Week 2 has already started." },
              { status: 409 },
            ),
      );
      const { training } = await import("./index");
      await training.initialize();
      await training.sync();
      await expect(
        training.command(type, { mesoId: "meso", weekIdx: 1 }),
      ).rejects.toThrow("Week 2 has already started.");
      expect(JSON.parse(await training.exportPending())).toEqual([]);
    },
  );

  it("compares a conflicting local set with the canonical server value", async () => {
    vi.useFakeTimers();
    vi.stubGlobal("indexedDB", fakeStorage());
    vi.stubGlobal("BroadcastChannel", undefined);
    vi.stubGlobal("navigator", { locks: fakeLocks() });
    vi.stubGlobal("window", { addEventListener() {} });
    vi.stubGlobal("document", {
      addEventListener() {},
      visibilityState: "visible",
    });
    const tables: Record<string, unknown[]> = Object.fromEntries(
      [
        "mesocycles",
        "exercises",
        "exercise_slots",
        "week_targets",
        "program_days",
        "day_overrides",
        "session_logs",
        "set_entries",
        "settings",
      ].map((k) => [k, []]),
    );
    tables.set_entries = [
      {
        id: "set",
        session_id: "session",
        slot_id: "slot",
        exercise_id: "exercise",
        set_index: 0,
        weight: 80,
        done: 1,
      },
    ];
    vi.stubGlobal("fetch", async (path: string) =>
      String(path).startsWith("/api/v1/sync")
        ? Response.json({
            epoch: "dataset",
            cursor: 0,
            snapshot: tables,
            revisions: [],
          })
        : Response.json(
            { code: "conflict", message: "Changed on another device." },
            { status: 409 },
          ),
    );
    const { training } = await import("./index");
    let state: any;
    training.subscribe((s) => {
      state = s;
    });
    await training.initialize();
    await training.sync();
    await training.command("upsertSetEntry", {
      sessionId: "session",
      slotId: "slot",
      exerciseId: "exercise",
      setIndex: 0,
      weight: 90,
      done: true,
    });
    await training.sync();
    expect(state.tables.set_entries[0].weight).toBe(90);
    expect(state.conflicts[0].localValue.weight).toBe(90);
    expect(state.conflicts[0].serverValue.weight).toBe(80);
  });

  it("surfaces an unsupported browser instead of leaving first use spinning", async () => {
    vi.useFakeTimers();
    vi.stubGlobal("indexedDB", fakeStorage());
    vi.stubGlobal("BroadcastChannel", undefined);
    vi.stubGlobal("navigator", {});
    vi.stubGlobal("window", { addEventListener() {} });
    vi.stubGlobal("document", {
      addEventListener() {},
      visibilityState: "visible",
    });
    const { training } = await import("./index");
    let error: string | undefined;
    training.subscribe((s) => {
      error = s.error;
    });
    await training.initialize();
    expect(error).toContain("safe multi-tab storage");
  });

  it("applies a page of changes without searching the table for each row", async () => {
    const { tables } = offlineWorkout();
    tables.set_entries = [
      { id: "kept", reps: 1 },
      { id: "updated", reps: 1 },
      { id: "removed", reps: 1 },
    ];
    tables.settings = [{ key: "theme", value: "dark" }];
    const change = (table: string, row: object, deleted = 0) => ({
      table,
      data: JSON.stringify(row),
      deleted,
    });
    let cursor = 0;
    vi.stubGlobal("fetch", async () =>
      Response.json(
        cursor++ === 0
          ? { epoch: "dataset", cursor: 0, snapshot: tables, revisions: [] }
          : {
              epoch: "dataset",
              cursor: 1,
              changes: [
                change("set_entries", { id: "updated", reps: 2 }),
                change("set_entries", { id: "removed" }, 1),
                change("set_entries", { id: "missing" }, 1),
                change("set_entries", { id: "added", reps: 3 }),
                change("set_entries", { id: "added", reps: 4 }),
                change("settings", { key: "theme" }, 1),
                change("settings", { key: "theme", value: "light" }),
              ],
            },
      ),
    );
    const { training } = await import("./index");
    let state: any;
    training.subscribe((s) => {
      state = s;
    });
    await training.initialize();
    await training.sync();
    const search = vi.spyOn(Array.prototype, "findIndex");
    await training.sync();
    expect(search).not.toHaveBeenCalled();
    search.mockRestore();
    expect(state.tables.set_entries).toEqual([
      { id: "kept", reps: 1 },
      { id: "updated", reps: 2 },
      { id: "added", reps: 4 },
    ]);
    expect(state.tables.settings).toEqual([{ key: "theme", value: "light" }]);
  });

  async function syncedAccount(tables: Record<string, any[]>) {
    const broadcasts: unknown[] = [];
    vi.stubGlobal(
      "BroadcastChannel",
      class {
        postMessage(message: unknown) {
          broadcasts.push(message);
        }
        close() {}
      },
    );
    const server = {
      online: true,
      page: { cursor: 1, changes: [] as object[] },
      requests: 0,
    };
    const account: any = {
      id: "account",
      signal: new AbortController().signal,
      assertActive() {},
      async fetch(path: string) {
        server.requests++;
        if (!server.online) throw new Error("offline");
        return Response.json(
          path.includes("cursor=")
            ? { epoch: "dataset", ...server.page }
            : {
                epoch: "dataset",
                cursor: 1,
                snapshot: tables,
                revisions: [],
              },
        );
      },
    };
    const { Training } = await import("./index");
    const training = new Training(account);
    const view = { state: undefined as any };
    training.subscribe((s) => {
      view.state = s;
    });
    await training.sync();
    broadcasts.length = 0;
    return { training, server, broadcasts, view };
  }

  it("does not write or broadcast when a sync changes nothing", async () => {
    const { storage, tables } = offlineWorkout();
    const { training, server, broadcasts, view } = await syncedAccount(tables);
    const before = { ...storage.writes };
    server.online = false;
    await expect(training.sync()).rejects.toThrow("offline");
    expect(view.state.connected).toBe(false);
    server.online = true;
    await training.sync();
    expect(storage.writes).toEqual(before);
    expect(broadcasts).toEqual([]);
    expect(view.state.connected).toBe(true);
    expect(view.state.error).toBeUndefined();
    training.close();
  });

  it.each([
    ["cursor", { cursor: 2, changes: [] }],
    [
      "revisions",
      {
        cursor: 1,
        changes: [
          {
            table: "sg_revisions",
            deleted: 0,
            data: JSON.stringify({ resource: "program", revision: 4 }),
          },
        ],
      },
    ],
  ])("saves a pull that only advances the %s", async (_, page) => {
    const { storage, tables } = offlineWorkout();
    const { training, server, broadcasts } = await syncedAccount(tables);
    const before = storage.writes.replica;
    server.page = page;
    await training.sync();
    expect(storage.writes.replica).toBe(before + 1);
    expect(broadcasts).toEqual(["changed"]);
    training.close();
  });

  it("does not poll while the document is hidden", async () => {
    const { tables } = offlineWorkout();
    const { training, server } = await syncedAccount(tables);
    await training.initialize();
    await training.sync();
    const document = globalThis.document as any;
    document.visibilityState = "hidden";
    const before = server.requests;
    await vi.advanceTimersByTimeAsync(60000);
    expect(server.requests).toBe(before);
    document.visibilityState = "visible";
    await vi.advanceTimersByTimeAsync(15000);
    expect(server.requests).toBeGreaterThan(before);
    training.close();
  });

  it("picks an unused suffixed session id when a moved session occupies the base id", async () => {
    const { tables } = offlineWorkout();
    const namespace = "6ba7b811-9dad-11d1-80b4-00c04fd430c8";
    const baseId = uuidv5("strength-guru/session/meso/0/0", namespace);
    const suffixedId = uuidv5("strength-guru/session/meso/0/0/1", namespace);
    const movedSession = {
      id: baseId,
      mesocycle_id: "meso",
      week_idx: 0,
      day_idx: 1,
      started_at: 0,
    };
    tables.session_logs = [movedSession];
    let online = true;
    vi.stubGlobal("fetch", async (path: string, options?: RequestInit) => {
      if (!online) throw new Error("offline");
      if (path.startsWith("/api/v1/sync"))
        return Response.json({
          epoch: "dataset",
          cursor: 0,
          snapshot: tables,
          revisions: [],
        });
      const { type, payload } = JSON.parse(String(options?.body));
      if (type === "getOrCreateSessionLog") {
        const created = {
          id: suffixedId,
          mesocycle_id: payload.mesoId,
          week_idx: payload.weekIdx,
          day_idx: payload.dayIdx,
          started_at: Math.floor(new Date(payload.startedAt).getTime() / 1000),
        };
        tables.session_logs.push(created);
        return Response.json({
          revision: 1,
          resource: `session:${payload.mesoId}:${payload.weekIdx}:${payload.dayIdx}`,
          result: {
            id: created.id,
            mesocycleId: created.mesocycle_id,
            weekIdx: created.week_idx,
            dayIdx: created.day_idx,
            startedAt: payload.startedAt,
          },
        });
      }
      tables.set_entries.push({
        id: "new-set",
        session_id: payload.sessionId,
        slot_id: payload.slotId,
        exercise_id: payload.exerciseId,
        set_index: payload.setIndex,
        weight: payload.weight,
        reps: payload.reps,
        rir: payload.rir,
        done: payload.done ? 1 : 0,
      });
      return Response.json({
        revision: 1,
        resource: `set:${payload.sessionId}:${payload.slotId}:${payload.setIndex}`,
        result: null,
      });
    });
    const { training } = await import("./index");
    let state: any;
    training.subscribe((s) => {
      state = s;
    });
    await training.initialize();
    await training.sync();
    online = false;
    const session = await training.command("getOrCreateSessionLog", {
      mesoId: "meso",
      weekIdx: 0,
      dayIdx: 0,
    });
    expect(session.id).not.toBe(baseId);
    expect(session.id).toBe(suffixedId);
    expect(state.tables.session_logs).toHaveLength(2);
    expect(state.tables.session_logs.map((row: any) => row.id)).toEqual([
      baseId,
      suffixedId,
    ]);
    await training.command("upsertSetEntry", {
      sessionId: session.id,
      slotId: "slot",
      exerciseId: "exercise",
      setIndex: 0,
      weight: 60,
      reps: 10,
      rir: 2,
      done: true,
    });
    expect(
      state.tables.set_entries.filter((row: any) => row.session_id === baseId),
    ).toEqual([]);
    expect(
      state.tables.set_entries.filter(
        (row: any) => row.session_id === suffixedId,
      ),
    ).toHaveLength(1);
    await training.sync().catch(() => {});
    online = true;
    await training.sync();
    expect(JSON.parse(await training.exportPending())).toEqual([]);
    expect(state.tables.session_logs).toHaveLength(2);
  });

  it("redirects only sets queued after an accepted legacy session create", async () => {
    vi.useFakeTimers();
    const namespace = "6ba7b811-9dad-11d1-80b4-00c04fd430c8";
    const baseId = uuidv5("strength-guru/session/meso/0/0", namespace);
    const suffixedId = uuidv5("strength-guru/session/meso/0/0/1", namespace);
    const tables: Record<string, any[]> = Object.fromEntries(
      [
        "mesocycles",
        "exercises",
        "exercise_slots",
        "week_targets",
        "program_days",
        "day_overrides",
        "session_logs",
        "set_entries",
        "settings",
      ].map((k) => [k, []]),
    );
    tables.session_logs = [
      {
        id: baseId,
        mesocycle_id: "meso",
        week_idx: 0,
        day_idx: 1,
        started_at: 0,
      },
    ];
    const setId = (sessionId: string, setIndex = 1) =>
      uuidv5(`strength-guru/set/${sessionId}/slot/${setIndex}`, namespace);
    const makeDelete = (id: string, setIndex: number) => {
      const set = makeSet(id, setIndex);
      return {
        ...set,
        body: {
          ...set.body,
          type: "deleteSetEntry",
          payload: { id: setId(baseId, setIndex), resource: set.resource },
        },
      };
    };
    const makeSet = (id: string, setIndex: number) => ({
      id,
      resource: `set:${baseId}:slot:${setIndex}`,
      body: {
        operationId: id,
        epoch: "dataset",
        type: "upsertSetEntry",
        payload: {
          sessionId: baseId,
          slotId: "slot",
          exerciseId: "exercise",
          setIndex,
          weight: 50,
          reps: 8,
          rir: 2,
          done: true,
          loggedAt: "2026-01-01T00:00:00Z",
        },
        expectedRevision: 0,
        expectedProgramRevision: 0,
      },
      state: "pending",
      sent: false,
    });
    vi.stubGlobal(
      "indexedDB",
      fakeStorage({
        epoch: "dataset",
        cursor: 0,
        tables,
        revisions: {},
        outbox: [
          { ...makeSet("conflicting-set", 0), state: "conflict", sent: true },
          makeSet("set-before", 0),
          {
            id: "create-session",
            resource: "session:meso:0:0",
            body: {
              operationId: "create-session",
              epoch: "dataset",
              type: "getOrCreateSessionLog",
              payload: {
                mesoId: "meso",
                weekIdx: 0,
                dayIdx: 0,
                startedAt: "2026-01-01T00:00:00Z",
              },
              expectedRevision: 0,
              expectedProgramRevision: 0,
            },
            state: "pending",
            sent: false,
          },
          makeSet("set-after", 1),
          makeDelete("delete-after", 1),
          makeDelete("delete-moved", 2),
        ],
      }),
    );
    vi.stubGlobal("BroadcastChannel", undefined);
    vi.stubGlobal("navigator", { locks: fakeLocks() });
    vi.stubGlobal("window", { addEventListener() {} });
    vi.stubGlobal("document", {
      addEventListener() {},
      visibilityState: "visible",
    });
    const sentSets: Array<{ operationId: string; sessionId: string }> = [];
    const deleted: any[] = [];
    vi.stubGlobal("fetch", async (path: string, options?: RequestInit) => {
      if (path.startsWith("/api/v1/sync"))
        return Response.json({
          epoch: "dataset",
          cursor: 0,
          snapshot: tables,
          revisions: [],
        });
      const { operationId, type, payload } = JSON.parse(String(options?.body));
      if (type === "getOrCreateSessionLog") {
        const created = {
          id: suffixedId,
          mesocycle_id: payload.mesoId,
          week_idx: payload.weekIdx,
          day_idx: payload.dayIdx,
          started_at: Math.floor(new Date(payload.startedAt).getTime() / 1000),
        };
        tables.session_logs.push(created);
        return Response.json({
          revision: 1,
          resource: `session:${payload.mesoId}:${payload.weekIdx}:${payload.dayIdx}`,
          result: {
            id: created.id,
            mesocycleId: created.mesocycle_id,
            weekIdx: created.week_idx,
            dayIdx: created.day_idx,
            startedAt: payload.startedAt,
          },
        });
      }
      if (type === "deleteSetEntry") {
        deleted.push(payload);
        return Response.json({
          revision: 2,
          resource: payload.resource,
          result: null,
        });
      }
      sentSets.push({ operationId, sessionId: payload.sessionId });
      return Response.json({
        revision: 1,
        resource: `set:${payload.sessionId}:${payload.slotId}:${payload.setIndex}`,
        result: null,
      });
    });
    const { training } = await import("./index");
    await training.initialize();
    await training.sync();
    expect(sentSets).toEqual([
      { operationId: "set-after", sessionId: suffixedId },
    ]);
    expect(deleted).toEqual([
      { id: setId(suffixedId), resource: `set:${suffixedId}:slot:1` },
      { id: setId(baseId, 2), resource: `set:${baseId}:slot:2` },
    ]);
    const kept = JSON.parse(await training.exportPending());
    expect(kept.map((q: any) => q.body.payload.sessionId)).toEqual([
      baseId,
      baseId,
    ]);
  });

  const page = (tables: Record<string, any[]>, extra = {}) =>
    Response.json({
      epoch: "dataset",
      cursor: 0,
      snapshot: tables,
      revisions: [],
      ...extra,
    });
  async function started() {
    const { training } = await import("./index");
    await training.initialize();
    await training.sync();
    return training;
  }
  function stateOf(training: Awaited<ReturnType<typeof started>>) {
    let state: any;
    training.subscribe((next) => {
      state = next;
    });
    return state;
  }
  const logSession = {
    mesoId: "meso",
    weekIdx: 0,
    dayIdx: 0,
  };

  it("repeats a command whose successful reply was cut off", async () => {
    const { tables } = offlineWorkout();
    const operations: string[] = [];
    vi.stubGlobal("fetch", async (path: string, options?: RequestInit) => {
      if (path.startsWith("/api/v1/sync")) return page(tables);
      operations.push(JSON.parse(String(options?.body)).operationId);
      return operations.length === 1
        ? new Response('{"result":')
        : Response.json({ result: { id: "created" }, revision: 1 });
    });
    const training = await started();
    await expect(
      training.command("createMeso", { name: "Block" }),
    ).rejects.toThrow("reply was incomplete");
    expect(await training.command("createMeso", { name: "Block" })).toEqual({
      id: "created",
    });
    expect(new Set(operations).size).toBe(1);
  });

  it("keeps its data when a sync page is incomplete", async () => {
    const { tables } = offlineWorkout();
    let cut = false;
    vi.stubGlobal("fetch", async () =>
      cut ? Response.json({}) : page(tables),
    );
    const training = await started();
    cut = true;
    await expect(training.sync()).rejects.toThrow("reply was incomplete");
    cut = false;
    await training.sync();
    expect(stateOf(training).epoch).toBe("dataset");
    expect(stateOf(training).ready).toBe(true);
  });

  it.each([
    ["was never delivered", "dataset"],
    ["was applied without a reply", "restored"],
  ])("resumes after a restore that %s", async (_, epochAfter) => {
    const { tables } = offlineWorkout();
    let epoch = "dataset";
    const cancelled: string[] = [];
    vi.stubGlobal("fetch", async (path: string, options?: RequestInit) => {
      if (path.startsWith("/api/v1/sync")) return page(tables, { epoch });
      if (path.endsWith("backups/restore")) throw new TypeError("offline");
      if (path.endsWith("backups/cancel")) {
        cancelled.push(JSON.parse(String(options?.body)).token);
        epoch = epochAfter;
        return Response.json({ ok: true });
      }
      const { payload } = JSON.parse(String(options?.body));
      return Response.json({ result: { id: "session", ...payload }, revision: 1 });
    });
    const training = await started();
    await expect(training.restore("token")).rejects.toThrow("offline");
    await expect(
      training.command("getOrCreateSessionLog", logSession),
    ).rejects.toThrow("awaiting confirmation");
    await training.sync();
    expect(cancelled).toEqual(["token"]);
    expect(stateOf(training).epoch).toBe(epochAfter);
    expect(
      await training.command("getOrCreateSessionLog", logSession),
    ).toBeTruthy();
    await training.sync();
    expect(cancelled).toHaveLength(1);
  });

  it("keeps an unsettled restore until the server confirms it is over", async () => {
    const { tables } = offlineWorkout();
    const restored: string[] = [];
    const cancelled: string[] = [];
    let failing = true;
    vi.stubGlobal("fetch", async (path: string, options?: RequestInit) => {
      if (path.startsWith("/api/v1/sync")) return page(tables);
      const { token } = JSON.parse(String(options?.body));
      if (path.endsWith("backups/restore")) {
        restored.push(token);
        throw new TypeError("offline");
      }
      if (failing)
        return Response.json(
          { code: "request_failed", message: "Not completed." },
          { status: 500 },
        );
      cancelled.push(token);
      return Response.json({ ok: true });
    });
    const training = await started();
    await expect(training.restore("first")).rejects.toThrow("offline");
    await expect(training.restore("second")).rejects.toThrow("Not completed.");
    expect(restored).toEqual(["first"]);
    failing = false;
    await training.sync();
    expect(cancelled).toEqual(["first"]);
  });

  it("can discard a change the server failed to process", async () => {
    const { tables } = offlineWorkout();
    vi.stubGlobal("fetch", async (path: string) =>
      path.startsWith("/api/v1/sync")
        ? page(tables)
        : Response.json(
            { code: "request_failed", message: "Not completed." },
            { status: 500 },
          ),
    );
    const training = await started();
    await training.command("getOrCreateSessionLog", logSession);
    await expect(training.sync()).rejects.toThrow("Not completed.");
    const [{ id }] = JSON.parse(await training.exportPending());
    await training.discard(id);
    expect(JSON.parse(await training.exportPending())).toEqual([]);
  });

  it("does not discard a failed change that an earlier attempt may have saved", async () => {
    const { tables } = offlineWorkout();
    let attempts = 0;
    vi.stubGlobal("fetch", async (path: string) => {
      if (path.startsWith("/api/v1/sync")) return page(tables);
      if (attempts++ === 0) throw new TypeError("offline");
      return Response.json(
        { code: "request_failed", message: "Not completed." },
        { status: 500 },
      );
    });
    const training = await started();
    await training.command("getOrCreateSessionLog", logSession);
    await expect(training.sync()).rejects.toThrow("offline");
    await expect(training.sync()).rejects.toThrow("Not completed.");
    const [{ id }] = JSON.parse(await training.exportPending());
    await expect(training.discard(id)).rejects.toThrow("Reconnect to confirm");
  });

  it("leaves nothing to review after keeping a conflicting setting", async () => {
    const { tables } = offlineWorkout();
    let conflicts = 1;
    vi.stubGlobal("fetch", async (path: string) =>
      path.startsWith("/api/v1/sync")
        ? page(tables)
        : conflicts-- > 0
          ? Response.json(
              { code: "conflict", message: "Changed elsewhere." },
              { status: 409 },
            )
          : Response.json({ result: null, revision: 1 }),
    );
    const training = await started();
    await expect(
      training.command("setSetting", { key: "rest_sound", value: "on" }),
    ).rejects.toThrow();
    await training.keepLocal(stateOf(training).conflicts[0].id);
    expect(stateOf(training).conflicts).toEqual([]);
    expect(stateOf(training).pending).toBe(0);
  });

  it("keeps a guidance change queued by an older version", async () => {
    const { tables } = offlineWorkout();
    const expected: number[] = [];
    const resources: string[] = [];
    vi.stubGlobal("fetch", async (path: string, options?: RequestInit) => {
      if (path.startsWith("/api/v1/sync"))
        return page(tables, {
          revisions: [{ resource: "program", revision: 5 }],
        });
      const body = JSON.parse(String(options?.body));
      expected.push(body.expectedRevision);
      resources.push(body.resource);
      return expected.length > 1 && body.expectedRevision === 0
        ? Response.json({ result: null, revision: 1 })
        : Response.json(
            { code: "conflict", message: "Changed elsewhere." },
            { status: 409 },
          );
    });
    const training = await started();
    await expect(
      training.command("setSetting", { key: "target_guidance", value: "off" }),
    ).rejects.toThrow();
    const internals = training as any;
    await internals.lock(async () => {
      const replica = await internals.read();
      replica.outbox[0].resource = "program";
      delete replica.outbox[0].body.resource;
      await internals.changed(replica);
    });
    await training.keepLocal(stateOf(training).conflicts[0].id);
    expect(expected.at(-1)).toBe(0);
    expect(resources).toEqual([
      "setting:target_guidance",
      "setting:target_guidance",
    ]);
    expect(stateOf(training).conflicts).toEqual([]);
  });

  it("does not advance past a page without its contents", async () => {
    const { tables } = offlineWorkout();
    let reply: any = null;
    vi.stubGlobal("fetch", async () =>
      reply ? Response.json(reply) : page(tables),
    );
    const training = await started();
    const before = stateOf(training).tables;
    const { set_entries: _, ...partial } = tables;
    for (reply of [
      { epoch: "dataset", cursor: 9 },
      { epoch: "dataset", cursor: 9, snapshot: tables },
      { epoch: "dataset", cursor: 9, snapshot: partial, revisions: [] },
    ])
      await expect(training.sync()).rejects.toThrow("reply was incomplete");
    expect(stateOf(training).tables).toEqual(before);
    expect((await (training as any).read()).cursor).toBe(0);
  });

  it("repeats a command whose reply had no result", async () => {
    const { tables } = offlineWorkout();
    const operations: string[] = [];
    vi.stubGlobal("fetch", async (path: string, options?: RequestInit) => {
      if (path.startsWith("/api/v1/sync")) return page(tables);
      operations.push(JSON.parse(String(options?.body)).operationId);
      return Response.json(
        operations.length === 1
          ? { revision: 1 }
          : { result: { id: "created" }, revision: 1 },
      );
    });
    const training = await started();
    await expect(
      training.command("createMeso", { name: "Block" }),
    ).rejects.toThrow("reply was incomplete");
    expect(await training.command("createMeso", { name: "Block" })).toEqual({
      id: "created",
    });
    expect(new Set(operations).size).toBe(1);
  });

  it.each([
    ["createExerciseSlot", { mesoId: "meso", exerciseId: "bench" }, null],
    ["importMesoFromPlan", { data: {} }, {}],
    ["importHistory", { data: {} }, null],
  ])("repeats %s when its record is missing", async (type, payload, result) => {
    const { tables } = offlineWorkout();
    const operations: string[] = [];
    vi.stubGlobal("fetch", async (path: string, options?: RequestInit) => {
      if (path.startsWith("/api/v1/sync")) return page(tables);
      operations.push(JSON.parse(String(options?.body)).operationId);
      return Response.json({
        result: operations.length === 1 ? result : { id: "created" },
        revision: 1,
      });
    });
    const training = await started();
    await expect(training.command(type, payload)).rejects.toThrow(
      "reply was incomplete",
    );
    expect(await training.command(type, payload)).toEqual({ id: "created" });
    expect(new Set(operations).size).toBe(1);
  });

  it.each([
    "before",
    "after",
  ])("keeps an unconfirmed rating when its week moved %s the reply", async (when) => {
    const { tables } = offlineWorkout();
    const deleteWeek = () =>
      (tables.settings = [{ key: "deleted_weeks:meso", value: "1" }] as any);
    let loseReply = true;
    vi.stubGlobal("fetch", async (path: string) => {
      if (path.startsWith("/api/v1/sync")) return page(tables);
      if (loseReply) {
        loseReply = false;
        throw new Error("acknowledgement lost");
      }
      return Response.json({ result: null, revision: 1 });
    });
    const training = await started();
    const rate = (effort: string) =>
      training.command("rateWeek", {
        mesoId: "meso",
        weekIdx: 2,
        effort,
        expectedState: `before ${effort}`,
      });
    await expect(rate("harder")).rejects.toThrow("acknowledgement lost");
    if (when === "before") deleteWeek();
    await training.sync();
    if (when === "after") deleteWeek();
    await rate("easier");
    expect(stateOf(training).conflicts).toHaveLength(1);
  });

  it("sends a rating again once the effort has changed", async () => {
    const { tables } = offlineWorkout();
    const key = "weekly-effort:meso:1";
    const posted: any[] = [];
    let loseReply = true;
    const store = (value: string) =>
      (tables.settings = [{ key, value }] as any);
    vi.stubGlobal("fetch", async (path: string, options?: RequestInit) => {
      if (path.startsWith("/api/v1/sync")) return page(tables);
      const body = JSON.parse(String(options?.body));
      if (!posted.some((sent) => sent.operationId === body.operationId))
        store(body.payload.effort);
      posted.push(body);
      if (loseReply) {
        loseReply = false;
        throw new Error("acknowledgement lost");
      }
      return Response.json({ result: null, resource: `setting:${key}`, revision: 1 });
    });
    const training = await started();
    const rate = () =>
      training.command("rateWeek", {
        mesoId: "meso",
        weekIdx: 1,
        effort: "harder",
        expectedState: "shown",
      });
    await expect(rate()).rejects.toThrow("acknowledgement lost");
    await training.sync();
    store("easier");
    await rate();
    expect(tables.settings).toEqual([{ key, value: "harder" }]);
    expect(new Set(posted.map((body) => body.operationId)).size).toBe(2);
  });

  it("does not repeat a change that needs an app update", async () => {
    const { tables } = offlineWorkout();
    let sent = 0;
    vi.stubGlobal("fetch", async (path: string) => {
      if (path.startsWith("/api/v1/sync")) return page(tables);
      sent++;
      return Response.json(
        { code: "upgrade_required", message: "Update your app." },
        { status: 400 },
      );
    });
    const training = await started();
    await expect(
      training.command("setSetting", {
        key: "weekly-effort:meso:1",
        value: "harder",
      }),
    ).rejects.toThrow();
    await expect(
      training.keepLocal(stateOf(training).conflicts[0].id),
    ).rejects.toThrow("discard this edit");
    expect(sent).toBe(1);
  });

  it("forgets an unconfirmed rating once the week is rated again", async () => {
    const { tables } = offlineWorkout();
    let loseReply = true;
    let refuse = false;
    vi.stubGlobal("fetch", async (path: string) => {
      if (path.startsWith("/api/v1/sync")) return page(tables);
      if (loseReply) {
        loseReply = false;
        throw new Error("acknowledgement lost");
      }
      if (refuse)
        return Response.json(
          { code: "plan_changed", message: "This week has changed." },
          { status: 409 },
        );
      return Response.json({
        result: null,
        resource: "setting:weekly-effort:meso:1",
        revision: 1,
      });
    });
    const training = await started();
    const rate = (weekIdx: number, effort: string) =>
      training.command("rateWeek", {
        mesoId: "meso",
        weekIdx,
        effort,
        expectedState: `before ${effort}`,
      });
    await expect(rate(1, "harder")).rejects.toThrow("acknowledgement lost");
    await training.sync();
    await rate(2, "harder");
    expect(stateOf(training).conflicts).toHaveLength(1);
    refuse = true;
    await expect(rate(1, "as-planned")).rejects.toThrow("has changed");
    expect(stateOf(training).conflicts).toHaveLength(1);
    refuse = false;
    await rate(1, "easier");
    expect(stateOf(training).conflicts).toEqual([]);
  });

  it("keeps a rating receipt from a restored dataset for review", async () => {
    const { tables } = offlineWorkout();
    const key = "weekly-effort:meso:1";
    let epoch = "dataset";
    let posted = 0;
    const store = (value: string) =>
      (tables.settings = [{ key, value }] as any);
    vi.stubGlobal("fetch", async (path: string, options?: RequestInit) => {
      if (path.startsWith("/api/v1/sync"))
        return Response.json({
          epoch,
          cursor: 0,
          snapshot: tables,
          revisions: [],
        });
      store(JSON.parse(String(options?.body)).payload.effort);
      if (posted++ === 0) throw new Error("acknowledgement lost");
      return Response.json({
        result: null,
        resource: `setting:${key}`,
        revision: 1,
      });
    });
    const training = await started();
    const rate = () =>
      training.command("rateWeek", {
        mesoId: "meso",
        weekIdx: 1,
        effort: "harder",
        expectedState: "shown",
      });
    await expect(rate()).rejects.toThrow("acknowledgement lost");
    await training.sync();
    const sent = posted;
    epoch = "restored";
    store("easier");
    await expect(rate()).rejects.toThrow("different server dataset");
    expect(posted).toBe(sent);
    expect(tables.settings).toEqual([{ key, value: "easier" }]);
  });

  it("keeps a retried setting's receipt when the dataset changes", async () => {
    const { tables } = offlineWorkout();
    let epoch = "dataset";
    let posted = 0;
    let pullsAfterRetry = 0;
    vi.stubGlobal("fetch", async (path: string) => {
      if (path.startsWith("/api/v1/sync")) {
        if (posted === 2 && pullsAfterRetry++ === 1) epoch = "restored";
        return page(tables, { epoch });
      }
      if (posted++ === 0)
        return Response.json(
          { code: "conflict", message: "Changed elsewhere." },
          { status: 409 },
        );
      return Response.json({
        result: null,
        resource: "setting:rest_sound",
        revision: 1,
      });
    });
    const training = await started();
    await expect(
      training.command("setSetting", { key: "rest_sound", value: "on" }),
    ).rejects.toThrow();
    await training.keepLocal(stateOf(training).conflicts[0].id);
    expect(stateOf(training).conflicts.map((row: any) => row.code)).toEqual([
      "dataset_changed",
    ]);
  });

  it("still returns what a kept command created", async () => {
    const { tables } = offlineWorkout();
    let requests = 0;
    vi.stubGlobal("fetch", async (path: string) =>
      path.startsWith("/api/v1/sync")
        ? page(tables)
        : requests++ === 0
          ? Response.json(
              { code: "conflict", message: "Changed elsewhere." },
              { status: 409 },
            )
          : Response.json({ result: { id: "created" }, revision: 1 }),
    );
    const training = await started();
    const create = () => training.command("createMeso", { name: "Block" });
    await expect(create()).rejects.toThrow();
    await training.keepLocal(stateOf(training).conflicts[0].id);
    expect(await create()).toEqual({ id: "created" });
    expect(requests).toBe(2);
  });

  it("combines abort signals in browsers without AbortSignal.any", async () => {
    vi.stubGlobal(
      "AbortSignal",
      new Proxy(AbortSignal, {
        get: (target, key) =>
          key === "any" ? undefined : Reflect.get(target, key),
      }),
    );
    const { eitherSignal } = await import("./account");
    for (const index of [0, 1]) {
      const pair = [new AbortController(), new AbortController()];
      const either = eitherSignal(pair[0].signal, pair[1].signal);
      expect(either.aborted).toBe(false);
      pair[index].abort("stop");
      expect(either.aborted).toBe(true);
      expect(either.reason).toBe("stop");
    }
  });
});
