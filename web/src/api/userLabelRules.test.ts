import { describe, expect, it } from 'vitest'
import { isUserLabelAllowed, MAX_USER_LABEL_LEN } from './userLabelRules'

describe('userLabelRules', () => {
  it('blocks slurs', () => {
    expect(isUserLabelAllowed('hello retard')).toBe(false)
  })

  it('caps length', () => {
    expect(isUserLabelAllowed('a'.repeat(MAX_USER_LABEL_LEN + 1))).toBe(false)
  })

  it('allows normal labels', () => {
    expect(isUserLabelAllowed('North lot')).toBe(true)
  })

  it('blocks leetspeak', () => {
    expect(isUserLabelAllowed('r3tard')).toBe(false)
  })
})