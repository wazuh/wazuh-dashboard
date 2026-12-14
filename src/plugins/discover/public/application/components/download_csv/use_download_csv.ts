/*
 * Copyright OpenSearch Contributors
 * SPDX-License-Identifier: Apache-2.0
 */

import { useState } from 'react';
import { unparse } from 'papaparse';
import moment from 'moment';
import { saveAs } from 'file-saver';
import { useDiscoverContext } from '../../view_components/context';
import {
  DownloadCsvFormId,
  MAX_DOWNLOAD_CSV_COUNT,
  REPORTS_CSV_MAX_ROWS_SETTING,
} from './constants';
import { OpenSearchSearchHit } from '../../doc_views/doc_views_types';
import { useSelector } from '../../utils/state_management';
import { getLegacyDisplayedColumns } from '../default_discover_table/helper';
import { IndexPattern, UI_SETTINGS } from '../../../../../data/common';
import { getServices } from '../../../opensearch_dashboards_services';
import { DOC_HIDE_TIME_COLUMN_SETTING } from '../../../../common';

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

export interface UseDiscoverDownloadCsvProps {
  hits?: number;
  rows: OpenSearchSearchHit[];
  indexPattern: IndexPattern;
  onLoading(): void;
  onSuccess(): void;
  onError(): void;
}

export const formatRowsForCsv = ({
  displayedColumnNames,
  indexPattern,
}: {
  displayedColumnNames: string[];
  indexPattern: IndexPattern;
}) => (row: OpenSearchSearchHit) => {
  return displayedColumnNames.map((colName) => {
    const fieldInfo = indexPattern.fields.getByName(colName);

    if (typeof row === 'undefined') {
      return '';
    }

    if (fieldInfo?.type === '_source') {
      const formattedRow = indexPattern.formatHit(row, 'text');
      return JSON.stringify(formattedRow);
    }

    const formattedValue = indexPattern.formatField(row, colName, 'text');

    if (typeof formattedValue === 'undefined') {
      return '';
    }

    return formattedValue;
  });
};

export const saveDataAsCsv = (csvData: string) => {
  const blob = new Blob([csvData], { type: 'text/csv;charset=utf-8' });
  const fileName = `opensearch_export_${moment().format('YYYY-MM-DD')}`;
  saveAs(blob, fileName);
};

export const useDiscoverDownloadCsv = ({
  hits,
  rows,
  indexPattern,
  onLoading,
  onSuccess,
  onError,
}: UseDiscoverDownloadCsvProps) => {
  const { fetchForMaxCsvOption } = useDiscoverContext();
  const { uiSettings } = getServices();
  const [isLoading, setIsLoading] = useState(false);
  const maxCsvRows =
    uiSettings.get(REPORTS_CSV_MAX_ROWS_SETTING, MAX_DOWNLOAD_CSV_COUNT) ?? MAX_DOWNLOAD_CSV_COUNT;
  const displayedColumnNames = useSelector((state) => {
    const displayedColumns = getLegacyDisplayedColumns(
      state.discover.columns,
      indexPattern,
      uiSettings.get(DOC_HIDE_TIME_COLUMN_SETTING),
      uiSettings.get(UI_SETTINGS.SHORT_DOTS_ENABLE)
    );
    return displayedColumns.map((column) => column.name);
  });

  const downloadCsvForOption = async (option: DownloadCsvFormId) => {
    try {
      let rowsToDownload = rows;
      if (option === DownloadCsvFormId.Max) {
        setIsLoading(true);
        onLoading();
        if (!hits) throw new Error('No hits');
        const size = Math.min(hits || 0, maxCsvRows);
        rowsToDownload = await fetchForMaxCsvOption(size);
      }
      // Wazuh: neutralize spreadsheet formulae in the exported cells, not in the header.
      // const csvRowData = rowsToDownload.map(
      //   formatRowsForCsv({ displayedColumnNames, indexPattern })
      // );
      const csvRowData = rowsToDownload
        .map(formatRowsForCsv({ displayedColumnNames, indexPattern }))
        .map((row) => row.map(neutralizeCsvFormula));
      const csvData = unparse(
        { fields: displayedColumnNames, data: csvRowData },
        {
          quotes: uiSettings.get('csv:quoteValues', true),
          delimiter: uiSettings.get('csv:separator', ','),
          header: true,
        }
      );
      saveDataAsCsv(csvData);
      onSuccess();
    } catch (err) {
      // Abort is handled by use_download_csv_toasts
      if (err.name !== 'AbortError') {
        onError();
      }
    } finally {
      setIsLoading(false);
    }
  };

  return {
    downloadCsvForOption,
    isLoading,
    maxCsvRows,
  };
};
