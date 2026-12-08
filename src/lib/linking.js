import { supabase } from './supabase'
import { iconKeyForName } from './categoryIcons'

// Machines the telematics feeds send that aren't in Fleet yet (migration 020)
export async function fetchNewUnits() {
  const { data, error } = await supabase
    .from('new_telematics_units')
    .select('*')
    .order('first_seen_at', { ascending: false })
  return { units: data || [], error: error?.message || null }
}

export async function fetchDismissedUnits() {
  const { data } = await supabase
    .from('dismissed_telematics_units')
    .select('*')
    .order('dismissed_at', { ascending: false })
  return data || []
}

// Why one machine is or isn't linked
export async function fetchLinkStatus(assetId) {
  const { data } = await supabase.from('telematics_link_status').select('*').eq('asset_id', assetId).maybeSingle()
  return data
}

// In-service machines without a working link, for "Link to a machine in Fleet"
export async function fetchUnlinkedAssets() {
  const { data } = await supabase
    .from('telematics_link_status')
    .select('asset_id, asset_number, serial_number, link_status')
    .neq('link_status', 'linked')
    .order('asset_number')
  return data || []
}

export async function linkAsset(assetId, unitId) {
  const { data, error } = await supabase.rpc('link_asset_telematics', { p_asset: assetId, p_unit: unitId })
  if (error) throw new Error(error.message)
  return data
}

export async function dismissUnit(unitId, dismiss = true) {
  const { error } = await supabase.rpc('dismiss_telematics_unit', { p_unit: unitId, p_dismiss: dismiss })
  if (error) throw new Error(error.message)
}

// Machine type for a unit: Deere's type, else its name / model; Bell only makes articulated trucks
export function unitIconKey(unit) {
  return iconKeyForName(unit.deere_type) || iconKeyForName(unit.name) || iconKeyForName(unit.model)
    || (unit.source_code === 'bell' ? 'adt' : null)
}

// Best category for a unit: Deere's machine type by name, else the category with the same icon
export function guessCategory(unit, categories) {
  const type = (unit.deere_type || '').trim().toLowerCase()
  if (type) {
    const exact = categories.find((c) => c.name.trim().toLowerCase() === type)
    if (exact) return exact
  }
  const key = unitIconKey(unit)
  if (!key) return null
  return categories.find((c) => (c.icon || iconKeyForName(c.name)) === key) || null
}

// Starting values for "Add to Fleet"
export function prefillFromUnit(unit, categories) {
  return {
    asset_number: unit.suggested_number || '',
    make: unit.make || '',
    model: unit.model || '',
    serial_number: unit.serial_number || '',
    category_id: guessCategory(unit, categories)?.id || '',
  }
}

export const SOURCE_SHORT = {
  deere: 'John Deere',
  hitachi: 'Hitachi',
  bell: 'Bell',
  hyundai: 'Hyundai',
  onestep: 'OneStep',
}
