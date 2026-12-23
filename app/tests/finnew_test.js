// Tests for the bank statement formats of app/src/finnewpure.js (0320): SWIFT MT940 and ISO 20022 CAMT.053 into the rows the
// bank matching screen imports (+ money in, − money out), with the opening + lines = closing check.
// Run: node app/tests/finnew_test.js   (must end with "0 failed")
const fs = require('fs'), path = require('path'), vm = require('vm');
let pass = 0, fail = 0;
const ok = (c, name) => { if (c) pass++; else fail++; console.log((c ? 'PASS ' : 'FAIL ') + name); };
const ctx = {}; vm.createContext(ctx);
vm.runInContext(fs.readFileSync(path.join(__dirname, '../src/finnewpure.js'), 'utf8') + '\nthis.BSF = BSF;', ctx);
const { BSF } = ctx;

const mt = [':20:STMT2312', ':25:SA0380000000608010167519', ':28C:00001/001', ':60F:C231130SAR10000,00',
  ':61:2312011201D1250,50NTRFNONREF//B1-777', ':86:?20Rent December?21Office 4',
  ':61:231203C5000,NTRFINV-0042//B1-778', 'Customer transfer', ':86:Payment from Al Noor Trading',
  ':61:231204RC100,00NMSCREV1', ':86:Reversal of a credit',
  ':62F:C231204SAR13649,50', '-'].join('\r\n');
const a = BSF.parse(mt);
ok(a.format === 'MT940' && a.account === 'SA0380000000608010167519' && a.currency === 'SAR', 'MT940: format, account and currency');
ok(a.rows.length === 3, 'MT940: three lines');
ok(a.rows[0].day === '2023-12-01' && a.rows[0].amount === -1250.5, 'MT940: a debit is money out, the value date is the day');
ok(a.rows[1].amount === 5000 && a.rows[1].ref === 'INV-0042' && /Al Noor/.test(a.rows[1].desc) && /Customer transfer/.test(a.rows[1].desc), 'MT940: a credit with its reference, details and the supplementary line');
ok(/Rent December Office 4/.test(a.rows[0].desc), 'MT940: the structured :86: subfields read as text');
ok(a.rows[2].amount === -100, 'MT940: a reversal of a credit is money out');
ok(a.opening === 10000 && a.closing === 13649.5 && a.balanced === true, 'MT940: opening + lines = closing');
ok(BSF.parse(mt.replace('13649,50', '13000,00')).balanced === false, 'MT940: a statement that does not add up is flagged');
ok(BSF.parse(mt.replace(':61:231204RC100,00NMSCREV1', ':61:231204RD100,00NMSCREV1').replace('13649,50', '13849,50')).rows[2].amount === 100, 'MT940: a reversal of a debit is money in');

const camt = `<?xml version="1.0" encoding="UTF-8"?>
<Document xmlns="urn:iso:std:iso:20022:tech:xsd:camt.053.001.02"><BkToCstmrStmt><GrpHdr><MsgId>M1</MsgId></GrpHdr>
<Stmt><Id>S1</Id><Acct><Id><IBAN>SA4420000001234567891234</IBAN></Id><Ccy>SAR</Ccy></Acct>
<Bal><Tp><CdOrPrtry><Cd>OPBD</Cd></CdOrPrtry></Tp><Amt Ccy="SAR">2000.00</Amt><CdtDbtInd>CRDT</CdtDbtInd><Dt><Dt>2024-01-31</Dt></Dt></Bal>
<Bal><Tp><CdOrPrtry><Cd>CLBD</Cd></CdOrPrtry></Tp><Amt Ccy="SAR">2650.25</Amt><CdtDbtInd>CRDT</CdtDbtInd><Dt><Dt>2024-02-02</Dt></Dt></Bal>
<Ntry><NtryRef>N1</NtryRef><Amt Ccy="SAR">1000.00</Amt><CdtDbtInd>CRDT</CdtDbtInd><Sts>BOOK</Sts><BookgDt><Dt>2024-02-01</Dt></BookgDt>
 <AcctSvcrRef>BANK-REF-1</AcctSvcrRef><NtryDtls><TxDtls><RltdPties><Dbtr><Nm>Riyadh Supplies &amp; Co</Nm></Dbtr></RltdPties><RmtInf><Ustrd>INV-0100</Ustrd></RmtInf></TxDtls></NtryDtls></Ntry>
<Ntry><Amt Ccy="SAR">349.75</Amt><CdtDbtInd>DBIT</CdtDbtInd><Sts>BOOK</Sts><BookgDt><DtTm>2024-02-02T10:00:00</DtTm></BookgDt><AddtlNtryInf>Bank charges</AddtlNtryInf></Ntry>
<Ntry><Amt Ccy="SAR">99.00</Amt><CdtDbtInd>DBIT</CdtDbtInd><Sts>PDNG</Sts><BookgDt><Dt>2024-02-02</Dt></BookgDt></Ntry>
</Stmt></BkToCstmrStmt></Document>`;
const b = BSF.parse(camt);
ok(b.format === 'CAMT.053' && b.account === 'SA4420000001234567891234' && b.currency === 'SAR', 'CAMT.053: format, IBAN and currency');
ok(b.rows.length === 2, 'CAMT.053: booked entries only (a pending one is left out)');
ok(b.rows[0].amount === 1000 && b.rows[0].day === '2024-02-01' && b.rows[0].ref === 'BANK-REF-1' && /INV-0100/.test(b.rows[0].desc) && /Riyadh Supplies & Co/.test(b.rows[0].desc), 'CAMT.053: a credit with the bank reference, remittance and payer');
ok(b.rows[1].amount === -349.75 && b.rows[1].day === '2024-02-02' && b.rows[1].desc === 'Bank charges', 'CAMT.053: a debit, its date from DtTm');
ok(b.opening === 2000 && b.closing === 2650.25 && b.balanced === true, 'CAMT.053: opening + lines = closing');
const pre = camt.replace(/<(\/?)(\w+)/g, (m, s, t) => t === 'xml' ? m : `<${s}ns2:${t}`).replace('<ns2:Document xmlns=', '<ns2:Document xmlns:ns2=');
ok(BSF.parse(pre).rows.length === 2, 'CAMT.053: namespace prefixes are ignored');
ok(BSF.detect('date,amount\n2024-01-01,5') === null, 'a spreadsheet is left to the column reader');
let threw = false; try { BSF.parse('hello'); } catch (e) { threw = e.message === 'unknown-format'; }
ok(threw, 'an unknown file is refused, never half read');
console.log(`${pass} passed, ${fail} failed`);
process.exit(fail ? 1 : 0);
