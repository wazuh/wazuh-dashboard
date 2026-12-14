/*
 * SPDX-License-Identifier: Apache-2.0
 *
 * The OpenSearch Contributors require contributions made to
 * this file be licensed under the Apache-2.0 license or a
 * compatible open source license.
 *
 * Any modifications Copyright OpenSearch Contributors. See
 * GitHub history for details.
 */

/*
 * Licensed to Elasticsearch B.V. under one or more contributor
 * license agreements. See the NOTICE file distributed with
 * this work for additional information regarding copyright
 * ownership. Elasticsearch B.V. licenses this file to you under
 * the Apache License, Version 2.0 (the "License"); you may
 * not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *    http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing,
 * software distributed under the License is distributed on an
 * "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY
 * KIND, either express or implied.  See the License for the
 * specific language governing permissions and limitations
 * under the License.
 */

import { isObject } from 'lodash';
import { saveAs } from 'file-saver';

import { DataViewColumn, DataViewRow } from '../types';

const LINE_FEED_CHARACTER = '\r\n';
const nonAlphaNumRE = /[^a-zA-Z0-9]/;
const allDoubleQuoteRE = /"/g;
// Wazuh: a CSV cell that a spreadsheet would evaluate as a formula starts with `=`, `+`, `-`, `@`,
// a tab, a carriage return, or the fullwidth `＝`, `＋`, `－`, `＠`. Plain numbers such as `-5` are
// kept as they are. Keep it in sync with the other CSV writers (discover, inspector,
// vis_type_table), which share the trigger characters of the plugins repo helper
// `neutralize-csv-formula.ts`.
const CSV_FORMULA_REGEX = /^[=+\-@\t\r\uFF1D\uFF0B\uFF0D\uFF20]/;
const PLAIN_NUMBER_REGEX = /^[+-]?(?:\d+(?:[.,]\d+)*|[.,]\d+)(?:e[+-]?\d+)?%?$/i;

const neutralizeCsvFormula = (value: unknown) =>
  typeof value === 'string' && CSV_FORMULA_REGEX.test(value) && !PLAIN_NUMBER_REGEX.test(value)
    ? `'${value}`
    : value;

function escape(val: string, quoteValues: boolean) {
  if (isObject(val)) {
    val = (val as any).valueOf();
  }

  val = String(val);

  if (quoteValues && nonAlphaNumRE.test(val)) {
    val = `"${val.replace(allDoubleQuoteRE, '""')}"`;
  }

  return val;
}

function buildCsv(
  columns: DataViewColumn[],
  rows: DataViewRow[],
  csvSeparator: string,
  quoteValues: boolean,
  valueFormatter?: Function
) {
  // Build the header row by its names
  const header = columns.map((col) => escape(col.name, quoteValues));

  // Convert the array of row objects to an array of row arrays
  const orderedFieldNames = columns.map((col) => col.field);
  const csvRows = rows.map((row) => {
    return orderedFieldNames.map((field) =>
      // Wazuh: neutralize spreadsheet formulae in the exported cells, not in the header.
      // escape(valueFormatter ? valueFormatter(row[field]) : row[field], quoteValues)
      escape(
        neutralizeCsvFormula(valueFormatter ? valueFormatter(row[field]) : row[field]) as string,
        quoteValues
      )
    );
  });

  return (
    [header, ...csvRows].map((row) => row.join(csvSeparator)).join(LINE_FEED_CHARACTER) +
    LINE_FEED_CHARACTER
  ); // Add \r\n after last line
}

export function exportAsCsv({
  filename,
  columns,
  rows,
  valueFormatter,
  csvSeparator,
  quoteValues,
}: any) {
  const type = 'text/csv;charset=utf-8';

  const csv = new Blob([buildCsv(columns, rows, csvSeparator, quoteValues, valueFormatter)], {
    type,
  });
  saveAs(csv, filename);
}
