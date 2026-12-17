/*
 * Copyright OpenSearch Contributors
 * SPDX-License-Identifier: Apache-2.0
 */

import { IUiSettingsClient } from 'opensearch-dashboards/public';
import { FormattedColumn } from '../types';
import { toCsv } from './convert_to_csv_data';
import { IFieldFormat } from 'src/plugins/data/common';

const mockConvert = jest.fn((x) => x);
const defaultFormatter = { convert: (x) => mockConvert(x) } as IFieldFormat;

function implementConvert(nRow: number) {
  for (let i = 0; i < nRow; i++) {
    mockConvert.mockImplementationOnce((x) => x);
    mockConvert.mockImplementationOnce((x) => x);
    mockConvert.mockImplementationOnce((x) => {
      return parseFloat(x) * 100 + '%';
    });
  }
}

const columns = [
  {
    id: 'col-0-2',
    title: 'name.keyword: Descending',
    formatter: defaultFormatter,
    filterable: true,
  },
  {
    id: 'col-1-1',
    title: 'Count',
    formatter: defaultFormatter,
    filterable: false,
    sumTotal: 5,
    formattedTotal: 5,
    total: 5,
  },
  {
    id: 'col-1-1-percents',
    title: 'Count percentages',
    formatter: defaultFormatter,
    filterable: false,
  },
] as FormattedColumn[];

const rows = [
  { 'col-1-1-percents': 0.6, 'col-0-2': 'Alice', 'col-1-1': 3 },
  { 'col-1-1-percents': 0.2, 'col-0-2': 'Anthony', 'col-1-1': 1 },
  { 'col-1-1-percents': 0.2, 'col-0-2': 'Timmy', 'col-1-1': 1 },
];

const uiSettings = {
  get: (key: string) => {
    if (key === 'csv:separator') return ',';
    else if (key === 'csv:quoteValues') return true;
  },
} as IUiSettingsClient;

describe('toCsv', () => {
  it('should create csv rows if not formatted', () => {
    const result = toCsv(false, { rows, columns, uiSettings });
    expect(result).toEqual(
      '"name.keyword: Descending",Count,"Count percentages"\r\nAlice,3,"0.6"\r\nAnthony,1,"0.2"\r\nTimmy,1,"0.2"\r\n'
    );
  });

  it('should create csv rows if formatted', () => {
    implementConvert(3);
    const result = toCsv(true, { rows, columns, uiSettings });
    expect(result).toEqual(
      '"name.keyword: Descending",Count,"Count percentages"\r\nAlice,3,"60%"\r\nAnthony,1,"20%"\r\nTimmy,1,"20%"\r\n'
    );
  });

  // Wazuh: neutralize spreadsheet formulae in the exported cells
  it('should neutralize formula cells but keep numbers and the header', () => {
    const values = ['=1+1', '-2+3', '\uFF20a', '-5', '+1.5', 'a=1', -5];
    const formulaColumns = values.map((_value, index) => ({
      id: `col-${index}`,
      title: `@col${index}`,
      formatter: defaultFormatter,
    })) as FormattedColumn[];
    const row = Object.fromEntries(values.map((value, index) => [`col-${index}`, value]));
    const result = toCsv(true, {
      rows: [row],
      columns: formulaColumns,
      uiSettings: { get: (key: string) => (key === 'csv:separator' ? ';' : false) },
    } as any);
    expect(result).toEqual(
      `@col0;@col1;@col2;@col3;@col4;@col5;@col6\r\n'=1+1;'-2+3;'\uFF20a;-5;+1.5;a=1;-5\r\n`
    );
  });

  // Wazuh: a value that holds the separator stays in one cell even when quoteValues is off
  it('should quote a value that holds the separator when quoteValues is off', () => {
    const csvColumns = [
      { id: 'user', title: 'user, name', formatter: defaultFormatter },
      { id: 'tags', title: 'tags', formatter: defaultFormatter },
    ] as FormattedColumn[];
    const csvRows = [
      { user: 'foo,=1+1', tags: ['=1+1', 'x'] },
      { user: 'say "hi"', tags: 'a\nb' },
    ];
    const settings = {
      get: (key: string) => (key === 'csv:separator' ? ',' : false),
    } as IUiSettingsClient;
    const expected = `"user, name",tags\r\n"foo,=1+1","'=1+1,x"\r\n"say ""hi""","a\nb"\r\n`;
    expect(toCsv(false, { rows: csvRows, columns: csvColumns, uiSettings: settings } as any)).toBe(
      expected
    );
    expect(toCsv(true, { rows: csvRows, columns: csvColumns, uiSettings: settings } as any)).toBe(
      expected
    );
  });

  // Wazuh: neutralize spreadsheet formulae in the exported cells
  it('should neutralize formula cells when quoteValues is on', () => {
    const values = ['=1+1', '\t=1', '-', '-5KB', '-5', 'alice'];
    const csvColumns = values.map((_value, index) => ({
      id: `col-${index}`,
      title: `col${index}`,
      formatter: defaultFormatter,
    })) as FormattedColumn[];
    const row = Object.fromEntries(values.map((value, index) => [`col-${index}`, value]));
    expect(toCsv(true, { rows: [row], columns: csvColumns, uiSettings } as any)).toBe(
      `col0,col1,col2,col3,col4,col5\r\n"'=1+1","'\t=1","'-","'-5KB","-5",alice\r\n`
    );
  });
});
