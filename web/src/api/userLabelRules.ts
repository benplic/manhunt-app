/** Client-side user label guard. Keep tokens in sync with server/app/auth/text_policy.py. */

const BLOCKED = new Set([
  'nigger',
  'nigga',
  'faggot',
  'fag',
  'retard',
  'retarded',
  'kike',
  'chink',
  'spic',
  'tranny',
  'whore',
  'slut',
  'rape',
  'rapist',
  'nazi',
  'hitler',
  'kkk',
])

export const MAX_USER_LABEL_LEN = 40

const LEET: Record<string, string> = {
  '0': 'o',
  '1': 'i',
  '3': 'e',
  '4': 'a',
  '5': 's',
  '7': 't',
  '@': 'a',
  $: 's',
}

export function normalizeUserLabel(name: string): string {
  return name.trim().replace(/\s+/g, ' ')
}

function foldLeet(lower: string): string {
  return lower.replace(/[013457@$]/g, (ch) => LEET[ch] ?? ch)
}

function collapsedAlphaNum(lower: string): string {
  return lower.replace(/[^a-z0-9]+/g, '')
}

function tokenize(cleaned: string): Set<string> {
  const folded = foldLeet(cleaned.toLowerCase())
  const tokens = new Set<string>()
  const collapsed = collapsedAlphaNum(folded)
  if (collapsed) tokens.add(collapsed)
  for (const part of folded.split(/[^a-z0-9]+/)) {
    if (part.length >= 3) tokens.add(part)
  }
  return tokens
}

export function isUserLabelAllowed(name: string): boolean {
  const cleaned = normalizeUserLabel(name)
  if (!cleaned || cleaned.length > MAX_USER_LABEL_LEN) return false
  const tokens = tokenize(cleaned)
  for (const blocked of BLOCKED) {
    if (tokens.has(blocked)) return false
  }
  return true
}
