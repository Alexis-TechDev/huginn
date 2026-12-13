import { useEffect, useRef, useState, type FormEvent } from "react";
import { flushSync } from "react-dom";
import { LocationPreview, type ReferencePoint } from "./location-preview";

export type GeographicLinks = {
  company: string;
  companyName: string;
  policy: string;
  places: string;
  nearby: string;
  back: string;
};

type Place = {
  id: string;
  name: string;
  label: string;
  context?: string;
  kind: string;
  provenance: "offline_catalogue" | "manual";
  relation?: "within" | "nearby_outside";
};
type Target = {
  place: Place;
  priority: "primary" | "secondary" | "excluded";
  shape: "boundary" | "radius";
  radius_km: number | null;
};
type Settings = {
  coverage: string;
  matching: "strict" | "flexible";
  remote_services: boolean;
  remote_scope: "disabled" | "markets" | "worldwide" | "countries";
  remote_countries: string[];
  targets: Target[];
};
type Policy = {
  company: string;
  revision: number;
  settings: Settings;
  reference_points: ReferencePoint[];
  remote_country_options: { id: string; label: string }[];
};
type View =
  | { status: "loading" | "denied" }
  | { status: "failed"; message: string }
  | { status: "ready"; policy: Policy };

const kinds = ["country", "state", "lga", "city", "town", "community"];
const kindLabel = (kind: string) =>
  kind === "lga" ? "LGA" : kind.charAt(0).toUpperCase() + kind.slice(1);
const coverageOptions = {
  selected: "Selected locations",
  nationwide: "Nationwide",
  international: "International markets",
  global: "Global",
  remote: "Remote services",
};

class RequestError extends Error {
  constructor(
    readonly status: number,
    message: string,
  ) {
    super(message);
  }
}

function accessDenied(error: unknown) {
  return (
    error instanceof RequestError &&
    (error.status === 401 || error.status === 403)
  );
}

async function request<T>(path: string, options: RequestInit = {}): Promise<T> {
  const response = await fetch(path, {
    ...options,
    credentials: "same-origin",
    cache: "no-store",
    headers: { Accept: "application/json", ...options.headers },
  });
  if (!response.ok) {
    const body = await response.json().catch(() => null);
    throw new RequestError(
      response.status,
      typeof body?.error === "string"
        ? body.error
        : "The request could not be completed.",
    );
  }
  return response.json();
}

export function GeographicTargeting({ links }: { links: GeographicLinks }) {
  const [view, setView] = useState<View>({ status: "loading" });
  const [attempt, setAttempt] = useState(0);

  useEffect(() => {
    const controller = new AbortController();
    request<Policy>(links.policy, { signal: controller.signal })
      .then((policy) => {
        if (
          policy.company !== links.company ||
          !Number.isSafeInteger(policy.revision)
        ) {
          throw new Error("The policy did not match this company.");
        }
        if (!controller.signal.aborted) setView({ status: "ready", policy });
      })
      .catch((error: unknown) => {
        if (controller.signal.aborted) return;
        setView(
          accessDenied(error)
            ? { status: "denied" }
            : {
                status: "failed",
                message: "Geographic settings could not load.",
              },
        );
      });
    return () => controller.abort();
  }, [attempt, links.company, links.policy]);

  useEffect(() => {
    const discard = () => flushSync(() => setView({ status: "loading" }));
    const reauthorize = (event: PageTransitionEvent) => {
      if (event.persisted) {
        setView({ status: "loading" });
        setAttempt((value) => value + 1);
      }
    };
    window.addEventListener("pageshow", reauthorize);
    window.addEventListener("pagehide", discard);
    return () => {
      window.removeEventListener("pageshow", reauthorize);
      window.removeEventListener("pagehide", discard);
    };
  }, []);

  const reload = () => {
    setView({ status: "loading" });
    setAttempt((value) => value + 1);
  };

  return (
    <main className="mx-auto grid max-w-5xl min-w-0 gap-5 px-4 py-6 sm:px-8">
      <header className="grid gap-2">
        <a href={links.back} className="text-[var(--accent)] underline">
          Back to workspace
        </a>
        <h1 className="text-3xl font-semibold">Geographic targeting</h1>
        {view.status !== "denied" && <p>{links.companyName}</p>}
      </header>
      {view.status === "loading" && (
        <p role="status">Loading geographic settings…</p>
      )}
      {view.status === "failed" && (
        <div role="alert">
          <p>{view.message}</p>
          <button className="button" onClick={reload}>
            Retry loading settings
          </button>
        </div>
      )}
      {view.status === "denied" && (
        <p role="alert">
          You no longer have access to these geographic settings.
        </p>
      )}
      {view.status === "ready" && (
        <PolicyEditor
          links={links}
          initial={view.policy}
          denied={() => setView({ status: "denied" })}
          reload={reload}
        />
      )}
    </main>
  );
}

const panel =
  "grid gap-4 rounded-xl border border-[var(--border)] bg-[var(--panel)] p-4 sm:p-6";

function PolicyEditor({
  links,
  initial,
  denied,
  reload,
}: {
  links: GeographicLinks;
  initial: Policy;
  denied: () => void;
  reload: () => void;
}) {
  const [settings, setSettings] = useState(initial.settings);
  const [revision, setRevision] = useState(initial.revision);
  const [refs, setRefs] = useState(initial.reference_points);
  const [confirmation, setConfirmation] = useState(false);
  const [saving, setSaving] = useState(false);
  const [saved, setSaved] = useState(false);
  const [conflict, setConflict] = useState(false);
  const [message, setMessage] = useState("");
  const [nearby, setNearby] = useState<Place[]>([]);
  const [nearbyStatus, setNearbyStatus] = useState("");
  const [nearbyPlace, setNearbyPlace] = useState<Place | null>(null);
  const [nearbyError, setNearbyError] = useState(false);
  const nearbyRequest = useRef<AbortController | null>(null);
  const saveRequest = useRef<AbortController | null>(null);
  const manualSequence = useRef(0);
  const review = useRef<HTMLDialogElement>(null);

  useEffect(
    () => () => {
      nearbyRequest.current?.abort();
      saveRequest.current?.abort();
    },
    [],
  );

  function change(fields: Partial<Settings>) {
    setSaved(false);
    setSettings((current) => ({ ...current, ...fields }));
  }

  function suggestions(place: Place) {
    nearbyRequest.current?.abort();
    const controller = new AbortController();
    nearbyRequest.current = controller;
    setNearbyPlace(place);
    setNearby([]);
    setNearbyError(false);
    setNearbyStatus("Loading nearby suggestions…");
    request<{ places: Place[] }>(
      `${links.nearby}?${new URLSearchParams({ place_id: place.id })}`,
      { signal: controller.signal },
    )
      .then(({ places }) => {
        if (controller.signal.aborted) return;
        setNearby(places);
        setNearbyStatus(
          places.length ? "" : "No nearby areas in the offline catalogue.",
        );
      })
      .catch((error: unknown) => {
        if (controller.signal.aborted) return;
        if (accessDenied(error)) denied();
        else {
          setNearbyError(true);
          setNearbyStatus("Nearby suggestions are unavailable.");
        }
      });
  }

  function add(place: Place, priority: Target["priority"]) {
    if (settings.targets.some((target) => target.place.id === place.id)) return;
    if (settings.targets.length >= 20) {
      setMessage("A policy can have up to 20 target locations.");
      return;
    }
    setMessage("");
    change({
      targets: [
        ...settings.targets,
        { place, priority, shape: "boundary", radius_km: null },
      ],
    });
    if (place.provenance === "offline_catalogue" && !place.relation)
      suggestions(place);
  }

  function updateTarget(index: number, value: Partial<Target>) {
    change({
      targets: settings.targets.map((target, i) =>
        i === index ? { ...target, ...value } : target,
      ),
    });
  }

  function openReview(event: FormEvent) {
    event.preventDefault();
    if (saving || conflict) return;
    setConfirmation(true);
    review.current?.showModal();
  }

  async function save() {
    if (saving || !confirmation) return;
    const controller = new AbortController();
    saveRequest.current = controller;
    setSaving(true);
    setMessage("");
    const csrf =
      document.querySelector<HTMLMetaElement>('meta[name="csrf-token"]')
        ?.content ?? "";
    try {
      const targets = settings.targets.map(
        ({ place, priority, shape, radius_km }) => ({
          priority,
          shape,
          radius_km,
          ...(place.provenance === "manual"
            ? {
                manual: {
                  name: place.name,
                  kind: place.kind,
                  context: place.context,
                },
              }
            : { id: place.id }),
        }),
      );
      const response = await request<Policy>(links.policy, {
        method: "PATCH",
        signal: controller.signal,
        headers: { "Content-Type": "application/json", "X-CSRF-Token": csrf },
        body: JSON.stringify({
          geographic_policy: { ...settings, revision, targets },
        }),
      });
      if (response.company !== links.company)
        throw new Error("The saved policy did not match this company.");
      if (controller.signal.aborted) return;
      setSettings(response.settings);
      setRevision(response.revision);
      setRefs(response.reference_points);
      setSaved(true);
    } catch (error) {
      if (controller.signal.aborted) return;
      if (accessDenied(error)) denied();
      else {
        if (error instanceof RequestError && error.status === 409)
          setConflict(true);
        setMessage(
          error instanceof RequestError
            ? error.message
            : "The policy could not be saved.",
        );
      }
    } finally {
      if (!controller.signal.aborted) {
        setSaving(false);
        review.current?.close();
      }
    }
  }

  return (
    <>
      <form className="grid gap-5" onSubmit={openReview}>
        <section className={panel} aria-labelledby="geo-search-heading">
          <h2 id="geo-search-heading" className="text-xl font-semibold">
            Where would you like your AI to search for potential customers?
          </h2>
          <PlaceSearch
            links={links}
            denied={denied}
            add={(place) => add(place, "primary")}
          />
          {nearbyPlace && (
            <div className="grid gap-2">
              <h3>Suggestions for {nearbyPlace.name}</h3>
              <p role="status">{nearbyStatus}</p>
              {nearbyError && (
                <button
                  className="button"
                  type="button"
                  onClick={() => suggestions(nearbyPlace)}
                >
                  Retry nearby suggestions
                </button>
              )}
              {!!nearby.length && (
                <ul className="grid gap-2">
                  {nearby.map((place) => (
                    <li
                      key={place.id}
                      className="flex flex-wrap items-center gap-2"
                    >
                      <span>
                        {place.label} · {kindLabel(place.kind)} ·{" "}
                        {place.relation === "within"
                          ? "Within the selected area"
                          : "Nearby, outside the selected area"}
                      </span>
                      <button
                        className="button"
                        disabled={settings.targets.some(
                          (target) => target.place.id === place.id,
                        )}
                        type="button"
                        onClick={() => add(place, "secondary")}
                        aria-label={`Add ${place.label} as a secondary market`}
                      >
                        Add as secondary
                      </button>
                      <button
                        className="button"
                        disabled={settings.targets.some(
                          (target) => target.place.id === place.id,
                        )}
                        type="button"
                        onClick={() => add(place, "excluded")}
                        aria-label={`Exclude ${place.label}`}
                      >
                        Exclude
                      </button>
                    </li>
                  ))}
                </ul>
              )}
            </div>
          )}
          <ManualPlace
            add={(name, context, kind) => {
              if (
                settings.targets.some(
                  ({ place }) =>
                    place.provenance === "manual" &&
                    place.name.toLowerCase() === name.toLowerCase() &&
                    place.context?.toLowerCase() === context.toLowerCase() &&
                    place.kind === kind,
                )
              )
                return;
              add(
                {
                  id: `unsaved:${++manualSequence.current}`,
                  name,
                  context,
                  label: `${name}, ${context}`,
                  kind,
                  provenance: "manual",
                },
                "primary",
              );
            }}
          />
        </section>
        <section className={panel} aria-labelledby="geo-rules-heading">
          <h2 id="geo-rules-heading" className="text-xl font-semibold">
            Targeting rules
          </h2>
          <div className="grid gap-3 sm:grid-cols-2">
            <label className="grid gap-1">
              Coverage
              <select
                value={settings.coverage}
                onChange={(event) => change({ coverage: event.target.value })}
              >
                {Object.entries(coverageOptions).map(([value, label]) => (
                  <option key={value} value={value}>
                    {label}
                  </option>
                ))}
              </select>
            </label>
            <label className="grid gap-1">
              Matching
              <select
                value={settings.matching}
                onChange={(event) =>
                  change({
                    matching: event.target.value as Settings["matching"],
                  })
                }
              >
                <option value="strict">Strict</option>
                <option value="flexible">Flexible within approved areas</option>
              </select>
            </label>
          </div>
          <label className="grid gap-1">
            Remote delivery
            <select
              value={settings.remote_scope}
              onChange={(event) => {
                const scope = event.target.value as Settings["remote_scope"];
                change({
                  remote_scope: scope,
                  remote_services: scope !== "disabled",
                  remote_countries:
                    scope === "countries" ? settings.remote_countries : [],
                });
              }}
            >
              <option value="disabled">Disabled</option>
              <option value="markets">Within approved markets</option>
              <option value="worldwide">Worldwide</option>
              <option value="countries">Within selected countries only</option>
            </select>
          </label>
          {settings.remote_scope === "countries" && (
            <fieldset className="grid gap-2">
              <legend>Countries allowed for remote delivery</legend>
              {initial.remote_country_options.map((country) => (
                <label key={country.id} className="flex items-center gap-2">
                  <input
                    type="checkbox"
                    checked={settings.remote_countries.includes(country.id)}
                    onChange={(event) =>
                      change({
                        remote_countries: event.target.checked
                          ? [...settings.remote_countries, country.id]
                          : settings.remote_countries.filter(
                              (id) => id !== country.id,
                            ),
                      })
                    }
                  />
                  {country.label}
                </label>
              ))}
            </fieldset>
          )}
          <p>
            Exclusions take priority. Nearby suggestions only become targets
            after you add and save them.
          </p>
          {!settings.targets.length && <p>No locations selected.</p>}
          <ul className="grid gap-3">
            {settings.targets.map((target, index) => (
              <li
                key={target.place.id}
                className="grid min-w-0 gap-2 rounded-lg border border-[var(--border)] p-3"
              >
                <p className="break-words font-semibold">
                  {target.place.label} · {kindLabel(target.place.kind)}
                </p>
                {target.place.provenance === "manual" && (
                  <p>Manually entered area</p>
                )}
                <div className="grid gap-2 sm:grid-cols-3">
                  <label className="grid gap-1">
                    Priority for {target.place.name}
                    <select
                      value={target.priority}
                      onChange={(event) =>
                        updateTarget(index, {
                          priority: event.target.value as Target["priority"],
                        })
                      }
                    >
                      <option value="primary">Primary</option>
                      <option value="secondary">Secondary</option>
                      <option value="excluded">Excluded</option>
                    </select>
                  </label>
                  <label className="grid gap-1">
                    Rule for {target.place.name}
                    <select
                      value={target.shape}
                      onChange={(event) =>
                        updateTarget(index, {
                          shape: event.target.value as Target["shape"],
                          radius_km:
                            event.target.value === "radius" ? 25 : null,
                        })
                      }
                    >
                      <option value="boundary">
                        {target.place.provenance === "manual"
                          ? "Named area"
                          : "Administrative area"}
                      </option>
                      <option
                        value="radius"
                        disabled={
                          !refs.some((point) => point.id === target.place.id)
                        }
                      >
                        Radius from catalogue point
                      </option>
                    </select>
                  </label>
                  {target.shape === "radius" && (
                    <label className="grid gap-1">
                      Radius for {target.place.name} (km)
                      <input
                        type="number"
                        min={1}
                        max={250}
                        required
                        value={target.radius_km ?? ""}
                        onChange={(event) =>
                          updateTarget(index, {
                            radius_km:
                              event.target.value === ""
                                ? null
                                : Number(event.target.value),
                          })
                        }
                      />
                    </label>
                  )}
                </div>
                <div className="flex flex-wrap gap-2">
                  <button
                    className="button"
                    type="button"
                    onClick={() =>
                      change({
                        targets: settings.targets.filter((_, i) => i !== index),
                      })
                    }
                    aria-label={`Remove ${target.place.label}`}
                  >
                    Remove
                  </button>
                  {target.place.provenance === "offline_catalogue" && (
                    <button
                      className="button"
                      type="button"
                      onClick={() => suggestions(target.place)}
                      aria-label={`Show nearby areas for ${target.place.label}`}
                    >
                      Nearby areas
                    </button>
                  )}
                </div>
              </li>
            ))}
          </ul>
          <div className="flex flex-wrap items-center gap-3">
            <button
              type="submit"
              className="button bg-[#233a56]"
              disabled={saving || conflict}
            >
              Review and save policy
            </button>
            {saved && <p role="status">Saved revision {revision}.</p>}
            {conflict && (
              <button className="button" type="button" onClick={reload}>
                Reload saved policy
              </button>
            )}
          </div>
          {message && <p role="alert">{message}</p>}
        </section>
      </form>
      <LocationPreview points={refs} />
      <dialog
        ref={review}
        aria-labelledby="geo-confirm-heading"
        onClose={() => setConfirmation(false)}
        onCancel={(event) => {
          if (saving) event.preventDefault();
        }}
      >
        <div className={panel}>
          <h2 id="geo-confirm-heading" className="text-xl font-semibold">
            Save this company’s targeting policy?
          </h2>
          <p>
            {coverageOptions[settings.coverage as keyof typeof coverageOptions]}{" "}
            · {settings.matching} · {settings.targets.length} location rules
          </p>
          <div className="flex flex-wrap gap-2">
            <button
              className="button"
              type="button"
              autoFocus
              disabled={saving}
              onClick={() => review.current?.close()}
            >
              Keep editing
            </button>
            <button
              className="button"
              type="button"
              disabled={saving}
              onClick={() => void save()}
            >
              {saving ? "Saving…" : "Confirm save"}
            </button>
          </div>
        </div>
      </dialog>
    </>
  );
}

function PlaceSearch({
  links,
  denied,
  add,
}: {
  links: GeographicLinks;
  denied: () => void;
  add: (place: Place) => void;
}) {
  const [query, setQuery] = useState("");
  const [attempt, setAttempt] = useState(0);
  const [state, setState] = useState<{
    query: string;
    places: Place[];
    message: string;
    failed?: boolean;
  }>({ query: "", places: [], message: "" });
  const deniedRef = useRef(denied);
  deniedRef.current = denied;
  const trimmed = query.trim();

  useEffect(() => {
    if (trimmed.length < 2) return;
    const controller = new AbortController();
    const timer = window.setTimeout(() => {
      request<{ places: Place[] }>(
        `${links.places}?${new URLSearchParams({ geo_query: trimmed })}`,
        { signal: controller.signal },
      )
        .then(({ places }) => {
          if (!controller.signal.aborted)
            setState({
              query: trimmed,
              places,
              message: places.length
                ? `${places.length} matching locations`
                : "No matching locations. Try another name or add a manual area.",
            });
        })
        .catch((error: unknown) => {
          if (controller.signal.aborted) return;
          if (accessDenied(error)) deniedRef.current();
          else
            setState({
              query: trimmed,
              places: [],
              failed: true,
              message:
                error instanceof RequestError
                  ? error.message
                  : "Location lookup is unavailable.",
            });
        });
    }, 250);
    return () => {
      clearTimeout(timer);
      controller.abort();
    };
  }, [trimmed, attempt, links.places]);

  const current = trimmed.length >= 2 && state.query === trimmed;
  return (
    <div className="grid gap-2">
      <label className="grid gap-1" htmlFor="geo-search">
        Search locations
      </label>
      <input
        id="geo-search"
        value={query}
        onChange={(event) => setQuery(event.target.value)}
        placeholder="e.g. Lagos"
        maxLength={80}
        autoComplete="off"
        aria-controls="geo-matches"
        onKeyDown={(event) => {
          if (event.key === "ArrowDown")
            document
              .querySelector<HTMLButtonElement>("#geo-matches button")
              ?.focus();
          if (event.key === "Enter") event.preventDefault();
        }}
      />
      <p role="status">
        {current
          ? state.message
          : trimmed.length >= 2
            ? "Looking up locations…"
            : "Enter at least two characters to search the offline catalogue."}
      </p>
      {current && state.failed && (
        <button
          className="button"
          type="button"
          onClick={() => {
            setState({ query: "", places: [], message: "" });
            setAttempt((value) => value + 1);
          }}
        >
          Retry lookup
        </button>
      )}
      <ul
        id="geo-matches"
        className="grid gap-2"
        aria-label="Matching locations"
      >
        {current &&
          state.places.map((place) => (
            <li key={place.id}>
              <button
                type="button"
                className="button w-full break-words text-left"
                onClick={() => {
                  add(place);
                  setQuery("");
                }}
              >
                {place.label} · {kindLabel(place.kind)}
              </button>
            </li>
          ))}
      </ul>
    </div>
  );
}

function ManualPlace({
  add,
}: {
  add: (name: string, context: string, kind: string) => void;
}) {
  const [name, setName] = useState("");
  const [context, setContext] = useState("");
  const [kind, setKind] = useState("community");
  return (
    <details>
      <summary>Add a manual area</summary>
      <div className="mt-3 grid gap-2 sm:grid-cols-2">
        <label className="grid gap-1">
          Place name
          <input
            value={name}
            maxLength={90}
            onChange={(event) => setName(event.target.value)}
          />
        </label>
        <label className="grid gap-1">
          Geographic context
          <input
            value={context}
            maxLength={90}
            onChange={(event) => setContext(event.target.value)}
            placeholder="State or province, country"
          />
        </label>
        <label className="grid gap-1">
          Place type
          <select
            value={kind}
            onChange={(event) => setKind(event.target.value)}
          >
            {kinds.map((value) => (
              <option key={value} value={value}>
                {kindLabel(value)}
              </option>
            ))}
          </select>
        </label>
        <button
          className="button self-end"
          type="button"
          disabled={!name.trim() || !context.trim()}
          onClick={() => {
            add(name.trim(), context.trim(), kind);
            setName("");
            setContext("");
          }}
        >
          Add manual area
        </button>
      </div>
    </details>
  );
}
