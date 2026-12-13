import { useEffect, useRef, useState } from "react";

export type ReferencePoint = {
  id: string;
  label: string;
  point: [number, number];
};
const MAX_AGE = 60_000;
const MAX_ACCURACY = 50_000;

type Position = {
  latitude: number;
  longitude: number;
  accuracy: number;
  timestamp: number;
};

function distance(
  position: Position,
  [latitude, longitude]: ReferencePoint["point"],
) {
  const radians = Math.PI / 180;
  const lat1 = position.latitude * radians;
  const lat2 = latitude * radians;
  const halfLat = (lat2 - lat1) / 2;
  const halfLon = ((longitude - position.longitude) * radians) / 2;
  const a =
    Math.sin(halfLat) ** 2 +
    Math.cos(lat1) * Math.cos(lat2) * Math.sin(halfLon) ** 2;
  return 6371 * 2 * Math.asin(Math.sqrt(Math.max(0, Math.min(1, a))));
}

export function LocationPreview({ points }: { points: ReferencePoint[] }) {
  const position = useRef<Position | null>(null);
  const generation = useRef(0);
  const [accuracy, setAccuracy] = useState<number | null>(null);
  const [radius, setRadius] = useState("25");
  const [message, setMessage] = useState("");
  const [preview, setPreview] = useState<{
    radius: number;
    matches: { label: string; km: number }[];
  } | null>(null);
  const [locating, setLocating] = useState(false);

  function clear() {
    generation.current++;
    position.current = null;
    setLocating(false);
    setAccuracy(null);
    setPreview(null);
    setMessage("");
  }

  useEffect(() => {
    window.addEventListener("pagehide", clear);
    return () => {
      generation.current++;
      position.current = null;
      window.removeEventListener("pagehide", clear);
    };
  }, []);

  useEffect(() => {
    if (accuracy === null || !position.current) return;
    const expiry = window.setTimeout(
      () => {
        clear();
        setMessage(
          "This location expired. Request it again or select a location manually.",
        );
      },
      Math.max(0, position.current.timestamp + MAX_AGE - Date.now()),
    );
    return () => clearTimeout(expiry);
  }, [accuracy]);

  function locate() {
    clear();
    if (!navigator.geolocation) {
      setMessage("Device location is unavailable. Select an area manually.");
      return;
    }
    const request = generation.current;
    setLocating(true);
    setMessage("Waiting for your device location…");
    navigator.geolocation.getCurrentPosition(
      ({ coords, timestamp }) => {
        if (request !== generation.current) return;
        setLocating(false);
        if (
          !Number.isFinite(timestamp) ||
          Date.now() - timestamp > MAX_AGE ||
          timestamp > Date.now() + 5_000
        ) {
          setMessage(
            "The device returned an expired location. Try again or select an area manually.",
          );
          return;
        }
        const { latitude, longitude, accuracy } = coords;
        if (
          ![latitude, longitude, accuracy].every(Number.isFinite) ||
          Math.abs(latitude) > 90 ||
          Math.abs(longitude) > 180 ||
          accuracy < 0 ||
          accuracy > MAX_ACCURACY
        ) {
          setMessage(
            "The device location is too imprecise. Select an area manually or try again.",
          );
          return;
        }
        position.current = { latitude, longitude, accuracy, timestamp };
        setAccuracy(Math.ceil(accuracy));
        setMessage(
          "Confirm a radius to preview nearby catalogue reference points.",
        );
      },
      (error) => {
        if (request !== generation.current) return;
        setLocating(false);
        setMessage(
          error.code === 1
            ? "Location permission was denied. Select an area manually."
            : error.code === 3
              ? "The device location request timed out. Try again or select an area manually."
              : "The device could not determine your location. Select an area manually.",
        );
      },
      { enableHighAccuracy: false, timeout: 8_000, maximumAge: 0 },
    );
  }

  function confirm() {
    const center = position.current;
    if (!center || Date.now() - center.timestamp > MAX_AGE) {
      clear();
      setMessage(
        "This location expired. Request it again or select a location manually.",
      );
      return;
    }
    const km = Number(radius);
    if (!Number.isInteger(km) || km < 1 || km > 250) {
      setMessage("Enter a temporary radius from 1 to 250 km.");
      return;
    }
    if (center.accuracy > km * 1000) {
      setMessage(
        "The device’s reported accuracy is wider than this radius. Increase the radius or select an area manually.",
      );
      return;
    }
    const matches = points
      .filter(({ point }) => point.every(Number.isFinite))
      .map(({ label, point }) => ({ label, km: distance(center, point) }))
      .filter((place) => place.km <= km)
      .sort((left, right) => left.km - right.km);
    setMessage("");
    setPreview({ radius: km, matches });
  }

  return (
    <section
      aria-labelledby="geo-preview-heading"
      className="grid gap-4 rounded-xl border border-[var(--border)] bg-[var(--panel)] p-4 sm:p-6"
    >
      <h2 id="geo-preview-heading" className="text-xl font-semibold">
        Temporary location preview
      </h2>
      <p>
        Preview catalogue reference points near your device. Your device
        location stays in this tab and cannot change the saved company policy.
      </p>
      <div className="flex flex-wrap gap-2">
        <button
          className="button"
          type="button"
          onClick={locate}
          disabled={locating}
        >
          Use my current location
        </button>
        {(locating || accuracy !== null) && (
          <button className="button" type="button" onClick={clear}>
            Clear temporary location
          </button>
        )}
      </div>
      {message && <p role="status">{message}</p>}
      {accuracy !== null && (
        <div className="flex flex-wrap items-end gap-2">
          <p className="w-full">Reported accuracy: about {accuracy} m.</p>
          <label className="grid gap-1">
            Temporary radius (km)
            <input
              type="number"
              min={1}
              max={250}
              value={radius}
              onChange={(event) => {
                setRadius(event.target.value);
                setPreview(null);
              }}
            />
          </label>
          <button className="button" type="button" onClick={confirm}>
            Confirm temporary location
          </button>
        </div>
      )}
      {preview && (
        <div role="status" className="grid gap-2">
          <p>
            {preview.matches.length
              ? `Catalogue reference points within ${preview.radius} km`
              : "No catalogue reference points in this radius. You can still select an area manually."}
          </p>
          {!!preview.matches.length && (
            <ul>
              {preview.matches.map((place) => (
                <li key={place.label}>
                  {place.label} · approximately{" "}
                  {Math.max(1, Math.round(place.km))} km
                </li>
              ))}
            </ul>
          )}
        </div>
      )}
    </section>
  );
}
