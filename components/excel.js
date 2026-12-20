import writeXlsxFile from 'write-excel-file/browser';
import { readSheet } from 'read-excel-file/browser';

export async function exportXlsx(fileName, sheetName, aoa) {
  const maxCols = aoa.reduce((m, row) => Math.max(m, row.length), 0);
  const widths = Array.from({ length: maxCols }, () => 12);

  let headerRowIdx = -1;
  for (let i = 0; i < aoa.length; i++) {
    if (aoa[i].length > 3 && aoa[i].every(v => typeof v === 'string')) {
      headerRowIdx = i;
      break;
    }
  }

  const rows = aoa.map((row, rIdx) => {
    const padded = Array.from({ length: maxCols }, (_, cIdx) => (row[cIdx] !== undefined ? row[cIdx] : null));
    return padded.map((val, cIdx) => {
      const str = val === null || val === undefined ? '' : String(val);
      widths[cIdx] = Math.min(38, Math.max(widths[cIdx], str.length + 4));

      if (rIdx === headerRowIdx) {
        return {
          value: str,
          type: String,
          fontWeight: 'bold',
          backgroundColor: '#0b4a8f',
          color: '#ffffff',
          align: 'center'
        };
      }
      if (rIdx < headerRowIdx && rIdx >= 0 && str) {
        return {
          value: str,
          type: String,
          fontWeight: cIdx === 0 ? 'bold' : undefined,
          backgroundColor: '#edf3fb',
          color: '#082347'
        };
      }
      if (typeof val === 'number') {
        return { value: val, type: Number, align: 'center' };
      }
      return { value: str, type: String };
    });
  });

  const cleanSheet = String(sheetName || 'Sheet1').replace(/[\\/?*[\]:]/g, '').slice(0, 31) || 'Sheet1';
  const cleanName = String(fileName || 'export.xlsx').replace(/[\\/:*?"<>|]/g, '-');

  await writeXlsxFile(rows, {
    sheet: cleanSheet,
    rightToLeft: true,
    columns: widths.map(w => ({ width: w }))
  }).toFile(cleanName);
}

function parseCsvLine(line) {
  const out = [];
  let cur = '', inQ = false;
  for (let i = 0; i < line.length; i++) {
    const ch = line[i];
    if (ch === '"') {
      if (inQ && line[i + 1] === '"') { cur += '"'; i++; }
      else inQ = !inQ;
    } else if ((ch === ',' || ch === ';') && !inQ) {
      out.push(cur.trim());
      cur = '';
    } else {
      cur += ch;
    }
  }
  out.push(cur.trim());
  return out;
}

export async function readTableFile(file) {
  const name = (file?.name || '').toLowerCase();
  let grid;
  if (name.endsWith('.csv')) {
    const txt = (await file.text()).replace(/^\uFEFF/, '');
    grid = txt.split(/\r?\n/).filter(l => l.trim()).map(parseCsvLine);
  } else {
    grid = await readSheet(file);
  }
  if (!grid || grid.length < 2) return [];
  const headers = grid[0].map(h => String(h || '').trim());
  return grid.slice(1).map(row => {
    const obj = {};
    headers.forEach((h, idx) => {
      if (h) obj[h] = row[idx] !== null && row[idx] !== undefined ? String(row[idx]).trim() : '';
    });
    return obj;
  });
}
