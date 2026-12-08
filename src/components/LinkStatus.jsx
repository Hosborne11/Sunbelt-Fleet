import { useEffect, useState } from 'react'
import { Link2 } from 'lucide-react'
import { timeAgo } from '../lib/telematics'
import { fetchLinkStatus, fetchNewUnits, linkAsset, SOURCE_SHORT } from '../lib/linking'

const src = (c) => SOURCE_SHORT[c.source_code] || c.source_name

// Explains why a machine isn't showing live telematics, and offers the fix
export default function LinkStatus({ asset, onLinked }) {
  const [status, setStatus] = useState(null)
  const [units, setUnits] = useState([])
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState(null)

  useEffect(() => {
    let live = true
    fetchLinkStatus(asset.id).then((s) => live && setStatus(s))
    fetchNewUnits().then(({ units: u }) => live && setUnits(u))
    return () => { live = false }
  }, [asset.id, asset.serial_number, asset.telematics_asset_id])

  async function link(unitId) {
    setBusy(true)
    setError(null)
    try {
      await linkAsset(asset.id, unitId)
      onLinked?.()
    } catch (e) {
      setError(e.message)
    }
    setBusy(false)
  }

  const LinkBtn = ({ unit, label }) => (
    <button
      disabled={busy}
      onClick={() => link(unit.id)}
      className="flex items-center gap-1.5 rounded bg-amber-400 px-3 py-1.5 text-sm font-medium text-graphite-950 hover:bg-amber-400/90 disabled:opacity-60"
    >
      <Link2 size={14} /> {label}
    </button>
  )

  if (!status) return <p className="mt-1.5 text-sm text-ink-500">Checking the telematics link…</p>
  const cands = status.candidates || []
  const serial = asset.serial_number

  let body
  switch (status.link_status) {
    case 'linked_inactive':
      body = (
        <>
          <p>
            Linked to its {status.linked_source_name || status.linked_source} unit, but that unit is still marked as
            sold from when a retired record held it, so live tracking is off.
          </p>
          <LinkBtn unit={{ id: asset.telematics_asset_id }} label="Turn live tracking back on" />
        </>
      )
      break
    case 'linked':
      body = (
        <p>
          Linked to its {status.linked_source_name || status.linked_source} unit
          {status.linked_last_seen_at ? `, last heard from ${timeAgo(status.linked_last_seen_at)}` : ''}. Live
          figures show after its next report.
        </p>
      )
      break
    case 'no_serial':
      body = <p>Add the machine's serial number (PIN) on its form. Fleet links it automatically once it matches a telematics unit.</p>
      break
    case 'pending': {
      const c = cands[0]
      body = (
        <>
          <p>Serial matches {c.name} from {src(c)}. It links on the next pass (within 30 minutes), or link it now.</p>
          <LinkBtn unit={c} label="Link now" />
        </>
      )
      break
    }
    case 'duplicate_serial': {
      const c = cands[0]
      body = (
        <>
          <p>
            {status.same_serial_assets} in Fleet has the same serial, so Fleet can't tell which machine is {c.name}.
            Fix the serial on the wrong one, or link this one:
          </p>
          <LinkBtn unit={c} label={`Link to ${c.name}`} />
        </>
      )
      break
    }
    case 'ambiguous':
      body = (
        <>
          <p>Serial {serial} matches {cands.length} telematics units. Pick the right one:</p>
          <ul className="space-y-1.5">
            {cands.map((c) => (
              <li key={c.id} className="flex items-center justify-between gap-2 rounded border border-graphite-700 px-3 py-2">
                <div className="min-w-0 text-xs">
                  <div className="truncate text-sm text-ink-100">{c.name}</div>
                  <div className="truncate font-mono text-ink-500">{src(c)} · {c.pin} · last report {timeAgo(c.last_seen_at)}</div>
                  {c.held_by && <div className="text-ink-500">Linked to {c.held_by}{c.held_by_status === 'retired' ? ' (retired)' : ''}</div>}
                </div>
                <LinkBtn unit={c} label="Link" />
              </li>
            ))}
          </ul>
        </>
      )
      break
    case 'taken': {
      const c = cands[0]
      body = (
        <>
          <p>
            Serial matches {c.name} from {src(c)}, but that unit is linked to {c.held_by}
            {c.held_by_status === 'retired' ? ', a retired record' : ''}.
            {c.held_by_status === 'retired'
              ? ' If this is the same machine back in service, move the link here.'
              : ' If that record is wrong, move the link here.'}
          </p>
          <LinkBtn unit={c} label={`Move link from ${c.held_by}`} />
        </>
      )
      break
    }
    default: // not_found
      body = (
        <>
          <p>
            {serial ? <>No telematics feed has sent a machine with serial <span className="font-mono">{serial}</span> yet. </> : null}
            Fleet checks John Deere, Hitachi, Bell and Hyundai every 30 minutes and links the machine as soon as it
            arrives. A machine new in Operations Center comes through once its JDLink connection is active (it shows
            on the Operations Center map with a location).
          </p>
          {units.length > 0 && (
            <select
              defaultValue=""
              disabled={busy}
              onChange={(e) => e.target.value && link(e.target.value)}
              className="input w-full"
            >
              <option value="" disabled>Serial typed differently? Pick its unit…</option>
              {units.map((u) => (
                <option key={u.telematics_asset_id} value={u.telematics_asset_id}>
                  {u.name} · {SOURCE_SHORT[u.source_code] || u.source_name} · {u.serial_number}
                </option>
              ))}
            </select>
          )}
        </>
      )
  }

  return (
    <div className="mt-1.5 space-y-2.5 text-sm text-ink-500">
      {body}
      {error && <p className="text-rust-400">{error}</p>}
    </div>
  )
}
