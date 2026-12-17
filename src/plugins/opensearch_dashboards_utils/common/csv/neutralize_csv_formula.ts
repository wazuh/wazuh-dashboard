/*
 * Copyright Wazuh
 * SPDX-License-Identifier: Apache-2.0
 */

// A CSV cell that a spreadsheet would evaluate as a formula starts with `=`, `+`, `-`, `@`, a tab,
// a carriage return, or the fullwidth `＝`, `＋`, `－`, `＠`. Keep the trigger characters in sync
// with the plugins repo helper `neutralize-csv-formula.ts`.
const CSV_FORMULA_REGEX = /^[=+\-@\t\r＝＋－＠]/;
// Plain numbers such as `-5`, `+1.5`, `-1,234.5`, `-1e3` or `-5%` stay numbers in the spreadsheet.
const PLAIN_NUMBER_REGEX = /^[+-]?(?:\d+(?:[.,]\d+)*|[.,]\d+)(?:e[+-]?\d+)?%?$/i;
const CSV_QUOTED_CHARACTERS_REGEX = /["\r\n]/;

/**
 * Prefixes with an apostrophe a cell value that a spreadsheet would evaluate as a formula, so it
 * opens as text. Values that are not strings and plain numbers are returned as they are. Stringify
 * the value before calling it, so that an array or an object is checked as it is written.
 */
export const neutralizeCsvFormula = <T>(value: T): T | string =>
  typeof value === 'string' && CSV_FORMULA_REGEX.test(value) && !PLAIN_NUMBER_REGEX.test(value)
    ? `'${value}`
    : value;

/**
 * Whether a CSV value must be quoted to stay in one cell: it holds the separator, a double quote,
 * a carriage return or a line feed. Without the quotes, `foo,=1+1` would open a new cell that
 * starts with `=`.
 */
export const csvValueNeedsQuotes = (value: string, separator: string) =>
  (separator !== '' && value.includes(separator)) || CSV_QUOTED_CHARACTERS_REGEX.test(value);
