/*
 * Copyright Wazuh
 * SPDX-License-Identifier: Apache-2.0
 */

import { saveAs } from 'file-saver';
import { exportAsCsv } from './export_csv';

jest.mock('file-saver', () => ({
  saveAs: jest.fn(),
}));

const readBlob = (blob: Blob) =>
  new Promise((resolve) => {
    const reader = new FileReader();
    reader.onload = () => resolve(reader.result);
    reader.readAsText(blob);
  });

const lastSavedBlob = () => {
  const calls = (saveAs as jest.MockedFunction<any>).mock.calls;
  return calls[calls.length - 1][0];
};

describe('exportAsCsv', () => {
  // Wazuh: neutralize spreadsheet formulae in the exported cells
  it('neutralizes formula cells but keeps numbers and the header', async () => {
    const values = ['=1+1', '-2+3', '\uFF20a', '-5', '+1.5', 'a=1'];
    exportAsCsv({
      filename: 'data.csv',
      columns: values.map((_value, index) => ({ name: `@col${index}`, field: `${index}` })),
      rows: [{ ...values.map((raw) => ({ raw })) }],
      valueFormatter: (item: { raw: unknown }) => item.raw,
      csvSeparator: ';',
      quoteValues: false,
    });

    const [blob, filename] = (saveAs as jest.MockedFunction<any>).mock.calls[0];
    expect(filename).toBe('data.csv');
    expect(await readBlob(blob)).toBe(
      `@col0;@col1;@col2;@col3;@col4;@col5\r\n'=1+1;'-2+3;'\uFF20a;-5;+1.5;a=1\r\n`
    );
  });

  // Wazuh: a value that holds the separator stays in one cell even when quoteValues is off
  it('quotes a value that holds the separator when quoteValues is off', async () => {
    exportAsCsv({
      filename: 'data.csv',
      columns: [
        { name: 'user, name', field: 'user' },
        { name: 'tags', field: 'tags' },
      ],
      rows: [
        { user: 'foo,=1+1', tags: ['=1+1', 'x'] },
        { user: 'say "hi"', tags: 'a\nb' },
      ],
      csvSeparator: ',',
      quoteValues: false,
    });

    expect(await readBlob(lastSavedBlob())).toBe(
      `"user, name",tags\r\n"foo,=1+1","'=1+1,x"\r\n"say ""hi""","a\nb"\r\n`
    );
  });

  // Wazuh: neutralize spreadsheet formulae in the exported cells
  it('neutralizes formula cells when quoteValues is on', async () => {
    const values = ['=1+1', '\t=1', '-', '-5KB', '-5', 'alice'];
    exportAsCsv({
      filename: 'data.csv',
      columns: values.map((_value, index) => ({ name: `col${index}`, field: `${index}` })),
      rows: [{ ...values }],
      csvSeparator: ',',
      quoteValues: true,
    });

    expect(await readBlob(lastSavedBlob())).toBe(
      `col0,col1,col2,col3,col4,col5\r\n"'=1+1","'\t=1","'-","'-5KB","-5",alice\r\n`
    );
  });
});
