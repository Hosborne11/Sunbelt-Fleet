import { createElement, forwardRef } from 'react'
import { Truck, Container, Wrench, CircleDot, Construction, Box } from 'lucide-react'
import { MACHINE_ICON_DATA, MACHINE_ICON_LABELS } from './machineIconData'

// Turn one entry of MACHINE_ICON_DATA into a component that takes lucide's props
function makeMachineIcon(key) {
  const Icon = forwardRef(function MachineIcon(
    { size = 24, strokeWidth = 2, color = 'currentColor', className = '', ...rest },
    ref,
  ) {
    return createElement(
      'svg',
      {
        ref, xmlns: 'http://www.w3.org/2000/svg', width: size, height: size, viewBox: '0 0 24 24',
        fill: 'none', stroke: color, strokeWidth, strokeLinecap: 'round', strokeLinejoin: 'round',
        className, 'aria-hidden': true, ...rest,
      },
      MACHINE_ICON_DATA[key].map(([tag, attrs], i) => createElement(tag, { key: i, ...attrs })),
    )
  })
  Icon.displayName = `MachineIcon(${key})`
  return Icon
}

const MACHINE_ICONS = Object.fromEntries(Object.keys(MACHINE_ICON_DATA).map((k) => [k, makeMachineIcon(k)]))

export const ICONS = {
  ...MACHINE_ICONS,
  truck: Truck,
  container: Container,
  wrench: Wrench,
  'circle-dot': CircleDot,
  construction: Construction,
  box: Box,
}

export const ICON_LABELS = {
  ...MACHINE_ICON_LABELS,
  truck: 'Box truck',
  container: 'Container',
  wrench: 'Tool / attachment',
  'circle-dot': 'Other',
  construction: 'Cone',
  box: 'Generic',
}

// Same rules migration 020 uses to set category icons, for categories that don't have one yet
const NAME_RULES = [
  [/skid|track loader|\bctl\b|compact track/i, 'skid-steer'],
  [/backhoe/i, 'backhoe'],
  [/excavat|trackhoe|track hoe/i, 'excavator'],
  [/dozer|crawler/i, 'dozer'],
  [/articulat|\badt\b|haul truck|off.?road truck/i, 'adt'],
  [/loader/i, 'wheel-loader'],
  [/roller|compactor|compaction|tamper/i, 'roller'],
  [/grader/i, 'grader'],
  [/trailer|lowboy/i, 'trailer'],
  [/dump/i, 'dump-truck'],
  [/pickup|pick-up|vehicle|work truck|service truck|\bvan\b|\bcar\b|\btrucks?\b/i, 'pickup'],
]

export function iconKeyForName(name) {
  if (!name) return null
  const hit = NAME_RULES.find(([re]) => re.test(name))
  return hit ? hit[1] : null
}

// The category's chosen icon; if it has none, one picked from its name; otherwise a plain box
export function iconFor(icon, categoryName) {
  if (icon && ICONS[icon]) return ICONS[icon]
  return ICONS[iconKeyForName(categoryName)] || Box
}
