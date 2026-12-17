// Input checks shared by pin-login and admin-employees.

// The PIN is the Auth password: exactly 6 digits.
export function isValidPin(pin: unknown): pin is string {
  return typeof pin === 'string' && /^\d{6}$/.test(pin)
}

export type Identifier =
  | { kind: 'email'; email: string }
  // anything else may be an employee number (raw value, e.g. "A001")
  // or a phone number (digits only, as stored by normalize_phone in SQL)
  | { kind: 'numberOrPhone'; employeeNumber: string; phone: string | null }

// What the employee typed on the login screen -> what to look up in profiles.
// Same normalization as normalize_email / normalize_phone in the database.
export function normalizeIdentifier(raw: unknown): Identifier | null {
  if (typeof raw !== 'string') return null
  const value = raw.trim()
  if (value === '') return null
  if (value.includes('@')) return { kind: 'email', email: value.toLowerCase() }
  const digits = value.replace(/\D/g, '')
  return { kind: 'numberOrPhone', employeeNumber: value, phone: digits === '' ? null : digits }
}
