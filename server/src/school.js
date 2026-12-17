// School communication, conferences and fee-ledger API.
// All school records are scoped to the authenticated user's school membership.
// A fee receipt is available only after an authorized staff member verifies payment.
import { randomUUID, randomBytes, createCipheriv, createDecipheriv, createHash } from 'node:crypto';
import { createDarajaProvider, isValidDarajaCallbackToken, normalizeMpesaPhone, resolveCallbackOutcome, callbackMatchesDarajaStatus, reconciliationRetryAt, isSandboxAllowedInProduction } from './payments.js';
import {getWorkspaceBillingStatus} from './workspace-billing-access.js';
import {normalizeFeeStructureInput, calculateSchoolFeeBalance, summarizeSchoolFeeLedger} from './school-fees.js';
import rateLimit from 'express-rate-limit';

export function encryptSchoolSecret(value, secret = process.env.SCHOOL_PAYMENT_ENCRYPTION_KEY) {
  if (typeof secret !== 'string' || secret.trim().length < 32) throw new Error('School payment encryption is not configured');
  const key = createHash('sha256').update(secret).digest();
  const iv = randomBytes(12);
  const cipher = createCipheriv('aes-256-gcm', key, iv);
  const encrypted = Buffer.concat([cipher.update(String(value), 'utf8'), cipher.final()]);
  return [iv.toString('hex'), cipher.getAuthTag().toString('hex'), encrypted.toString('hex')].join(':');
}

export function decryptSchoolSecret(value, secret = process.env.SCHOOL_PAYMENT_ENCRYPTION_KEY) {
  if (typeof value !== 'string' || !value || typeof secret !== 'string' || secret.trim().length < 32) throw new Error('School payment credentials or encryption key are not configured');
  const [iv, tag, encrypted] = value.split(':');
  if (!iv || !tag || !encrypted) throw new Error('Stored school payment credentials are invalid');
  const decipher = createDecipheriv('aes-256-gcm', createHash('sha256').update(secret).digest(), Buffer.from(iv, 'hex'));
  decipher.setAuthTag(Buffer.from(tag, 'hex'));
  return Buffer.concat([decipher.update(Buffer.from(encrypted, 'hex')), decipher.final()]).toString('utf8');
}

function escapeReceipt(value) {
  return String(value ?? '').replace(/[&<>"']/g, char => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[char]));
}

export function schoolPaymentMethodLabel(method) {
  const raw = String(method ?? '').trim().toLowerCase().replace(/[\s-]+/g, '_');
  return ({
    mpesa_paybill: 'M-Pesa Paybill', paybill: 'M-Pesa Paybill', m_pesa_paybill: 'M-Pesa Paybill',
    mpesa_till: 'M-Pesa Till', till: 'M-Pesa Till', buy_goods: 'M-Pesa Till', m_pesa_till: 'M-Pesa Till',
    mpesa_send_money: 'M-Pesa Send Money', send_money: 'M-Pesa Send Money', m_pesa_send_money: 'M-Pesa Send Money',
    mpesa_stk: 'M-Pesa (STK Push)', mpesa_stk_push: 'M-Pesa (STK Push)', 'm_pesa_(stk_push)': 'M-Pesa (STK Push)', stk: 'M-Pesa (STK Push)', stk_push: 'M-Pesa (STK Push)', daraja: 'M-Pesa (STK Push)',
    bank: 'Bank transfer', bank_transfer: 'Bank transfer', banktransfer: 'Bank transfer',
  })[raw] || null;
}

function renderSchoolReceipt(school, payment) {
  const esc = escapeReceipt;
  const method = schoolPaymentMethodLabel(payment.paymentMethod || payment.method) || 'Not recorded';
  const stamp = typeof school?.receiptStampDataUrl === 'string' &&
    /^data:image\/jpeg;base64,[A-Za-z0-9+/=\r\n]+$/.test(school.receiptStampDataUrl)
    ? '<img class="stamp" alt="School official stamp" src="' + school.receiptStampDataUrl + '">'
    : '';
  const amount = Number(payment.amount);
  const money = Number.isFinite(amount) ? amount.toLocaleString('en-KE', { minimumFractionDigits: 2, maximumFractionDigits: 2 }) : '—';
  const verified = payment.verifiedAt ? new Date(payment.verifiedAt).toLocaleString('en-KE') : 'Recorded by school';
  const verificationLabel = payment.confirmationSource === 'manual_review' ? 'MANUALLY REVIEWED' : 'PROVIDER CALLBACK VERIFIED';
  const verificationText = payment.confirmationSource === 'manual_review' ? 'The school manually reviewed the transaction evidence and recorded this payment. This is not a Safaricom callback confirmation.' : 'This payment was confirmed from a validated provider callback.';
  return '<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>Official school fee receipt</title><style>*{box-sizing:border-box}body{font:15px/1.6 "Trebuchet MS",Arial,Helvetica,sans-serif;max-width:760px;margin:28px auto;padding:20px;color:#102b46;background:#eaf0f7}.receipt{background:#fff;border:3px solid #173b60;border-radius:12px;overflow:hidden;box-shadow:0 10px 30px #102a4320}.brand{padding:28px 30px;background:linear-gradient(120deg,#102b46,#1d5274);color:#fff;border-bottom:8px solid #16a085}.brand h1{font-size:27px;font-weight:800;letter-spacing:.3px;margin:0 0 5px}.brand p{margin:0;color:#e1f3ff;font-size:12px;text-transform:uppercase;letter-spacing:1.6px;font-weight:700}.body{padding:26px 30px}.title{display:flex;align-items:center;justify-content:space-between;gap:16px;margin-bottom:20px}.title h2{margin:0;font-size:20px}.status{background:#e5f7ef;color:#17684f;border-radius:20px;padding:5px 11px;font-size:11px;font-weight:bold;white-space:nowrap}.amount{background:#eaf5ff;border:2px solid #8dbce2;border-left:8px solid #167d9a;border-radius:8px;padding:17px 18px;margin:20px 0}.amount small{display:block;color:#58708d;text-transform:uppercase;font-size:11px;font-weight:bold;letter-spacing:1px}.amount strong{display:block;font-size:29px;color:#12345a;margin-top:4px}.grid{display:grid;grid-template-columns:1fr 1fr;gap:16px 24px;margin:20px 0}.field{border:0;border-bottom:2px solid #d9e4ee;padding:0 0 11px;min-width:0}.field:nth-child(5){background:#e7f7f2;border:2px solid #159a80;border-radius:7px;padding:10px}.field:nth-child(8){background:#fff5df;border:2px solid #d99b26;border-radius:7px;padding:10px}.field span{display:block;color:#6b7c93;font-size:11px;text-transform:uppercase;letter-spacing:.65px;font-weight:bold}.field strong{display:block;margin-top:5px;overflow-wrap:anywhere;font-size:15px;font-weight:800;color:#102b46}.footer{display:flex;align-items:flex-end;justify-content:space-between;gap:20px;border-top:3px solid #173b60;padding-top:18px;margin-top:24px}.fine{font-size:11px;color:#6b7c93;max-width:60%}.stamp{display:block;max-width:150px;max-height:100px;object-fit:contain;opacity:.93}.actions{padding:0 30px 26px}button{background:#12345a;color:#fff;border:0;border-radius:8px;padding:11px 18px;font-weight:bold;cursor:pointer}@media(max-width:560px){body{padding:8px;margin:8px auto}.body,.brand{padding:20px}.grid{grid-template-columns:1fr}.title{align-items:flex-start;flex-direction:column}.footer{align-items:flex-start;flex-direction:column}.fine{max-width:100%}}@media print{body{margin:0;padding:0;background:#fff}.receipt{box-shadow:none;border-radius:0}.actions{display:none}}</style></head><body><main class="receipt"><header class="brand"><h1>' + esc(school?.name || 'School') + '</h1><p>Official school fee receipt</p></header><section class="body"><div class="title"><h2>Payment recorded</h2><span class="status">' + esc(verificationLabel) + '</span></div><p>' + esc(verificationText) + '</p><div class="amount"><small>Amount received</small><strong>KSh ' + esc(money) + '</strong></div><div class="grid"><div class="field"><span>Official receipt number</span><strong>' + esc(payment.mpesaReceipt || 'Not supplied') + '</strong></div><div class="field"><span>Chatify payment reference</span><strong>' + esc(payment.paymentReference || '—') + '</strong></div><div class="field"><span>Student name</span><strong>' + esc(payment.studentName || '—') + '</strong></div><div class="field"><span>Term / fee period</span><strong>' + esc(payment.term || '—') + '</strong></div><div class="field"><span>Payment method</span><strong>' + esc(method) + '</strong></div><div class="field"><span>Date verified</span><strong>' + esc(verified) + '</strong></div><div class="field"><span>Total term charge</span><strong>' + (Number.isSafeInteger(payment.chargeAmount) ? 'KSh ' + esc(Number(payment.chargeAmount).toLocaleString('en-KE')) : 'Refer to the school fee statement') + '</strong></div><div class="field"><span>Remaining balance</span><strong>' + (Number.isSafeInteger(payment.balance) ? 'KSh ' + esc(Number(payment.balance).toLocaleString('en-KE')) : 'Refer to the school fee statement') + '</strong></div></div><div class="footer"><div class="fine">Please retain this receipt for your records. For payment enquiries, quote the Chatify payment reference. Generated by Chatify; payment verification remains the responsibility of the school.</div>' + stamp + '</div></section><div class="actions"><button onclick="window.print()">Print / Save as PDF</button></div></main></body></html>';
}
export function schoolCallbackUrl() {
  const base = String(process.env.PUBLIC_API_URL || process.env.API_URL || '').trim();
  if (!base) throw new Error('Set PUBLIC_API_URL or API_URL to the public HTTPS API URL before enabling school M-Pesa');
  const token = String(process.env.SCHOOL_DARAJA_CALLBACK_TOKEN || '').trim();
  if (Buffer.byteLength(token, 'utf8') < 32) throw new Error('Set SCHOOL_DARAJA_CALLBACK_TOKEN to at least 32 random characters before enabling school M-Pesa');
  const url = new URL('/api/schools/daraja/callback/' + encodeURIComponent(token), base.replace(/\/$/, ''));
  if (url.protocol !== 'https:') throw new Error('School M-Pesa callback URL must be public HTTPS');
  return url.toString();
}

function providerForSchool(school) {
  const profile = school?.paymentProfile;
  if (!profile?.darajaConsumerKeyEnc || !profile?.darajaConsumerSecretEnc || !profile?.darajaPasskeyEnc) throw new Error('This school has not configured its own Daraja credentials.');
  const mode = profile.darajaMode || 'production';
  if (process.env.NODE_ENV === 'production' && mode === 'sandbox' && !isSandboxAllowedInProduction()) throw new Error('Production school sandbox payments require MPESA_ALLOW_SANDBOX_IN_PRODUCTION=true.');
  if (process.env.NODE_ENV === 'production' && mode !== 'production' && mode !== 'sandbox') throw new Error('Production school payments require explicit sandbox or production Daraja mode.');
  return createDarajaProvider({
    mode,
    consumerKey: decryptSchoolSecret(profile.darajaConsumerKeyEnc),
    consumerSecret: decryptSchoolSecret(profile.darajaConsumerSecretEnc),
    shortcode: profile.method === 'mpesa_paybill' ? profile.paybillNumber : profile.tillNumber,
    passkey: decryptSchoolSecret(profile.darajaPasskeyEnc),
    callbackUrl: schoolCallbackUrl(),
    transactionType: profile.method === 'mpesa_till' ? 'CustomerBuyGoodsOnline' : 'CustomerPayBillOnline',
  });
}

export function normalizeSchoolPaymentProfile(input = {}) {
  const method = ['mpesa_paybill', 'mpesa_till', 'bank'].includes(input.method) ? input.method : null;
  if (!method) throw new Error('Choose M-Pesa Paybill, M-Pesa Till or bank transfer');
  const paybillNumber = String(input.paybillNumber || '').trim().replace(/\s+/g, '');
  const tillNumber = String(input.tillNumber || '').trim().replace(/\s+/g, '');
  const accountNumber = String(input.accountNumber || '').trim().slice(0, 80);
  const bankName = String(input.bankName || '').trim().slice(0, 100);
  if (method === 'mpesa_paybill' && !/^\d{5,10}$/.test(paybillNumber)) throw new Error('Enter a valid school Paybill number');
  if (method === 'mpesa_till' && !/^\d{5,10}$/.test(tillNumber)) throw new Error('Enter a valid school Till number');
  if (method === 'bank' && (!bankName || !accountNumber)) throw new Error('Enter the school bank name and account number');
  return { method, paybillNumber: method === 'mpesa_paybill' ? paybillNumber : '', tillNumber: method === 'mpesa_till' ? tillNumber : '', accountNumber, bankName };
}

export function resolveSchoolMessageDestination(role, requestedAudience, recipientId) {
  const audience = String(requestedAudience || 'direct');
  const allowed = ['direct', 'all_parents', 'all_staff', 'all_school', 'school_inbox'];
  if (!['admin', 'staff', 'parent'].includes(role)) return { error: 'Your school role cannot send messages.' };
  if (['parent', 'staff'].includes(role)) {
    if (audience !== 'school_inbox' || recipientId) {
      return { error: 'Parents and staff must send messages to their school inbox; individual platform administrator recipients are not available.' };
    }
    return { audience: 'school_inbox', recipientId: undefined };
  }
  if (!allowed.includes(audience)) return { error: 'Unsupported message audience.' };
  return { audience, recipientId: audience === 'direct' ? recipientId : undefined };
}

export function registerSchoolRoutes({ app, auth, mongoose, User, emailProvider, platformFeeCollector }) {
  const O = mongoose.Schema.Types.ObjectId;
  const model = (name, schema) => mongoose.models[name] || mongoose.model(name, schema);
  const schoolDarajaCallbackRateLimit=rateLimit({windowMs:60000,max:60,standardHeaders:true,legacyHeaders:false,handler:(_req,res)=>res.status(429).json({error:'Too many provider callbacks. Retry later.'})});
  const School = model('SchoolWorkspace', new mongoose.Schema({
    name: { type: String, required: true, trim: true, maxlength: 160 },
    code: { type: String, required: true, trim: true, uppercase: true, maxlength: 24 },
    classNames: { type: [String], default: [] },
    officialPhone: { type: String, trim: true, maxlength: 24 },
    receiptStampDataUrl: { type: String, trim: true, maxlength: 1000000, default: '', select: false },
    staffInviteCode: { type: String, default: () => randomUUID().replace(/-/g, '').slice(0, 16).toUpperCase(), select: false },
    createdBy: { type: O, ref: 'User', required: true },
    billing: { type: mongoose.Schema.Types.Mixed, default: {} },
    paymentProfile: {
      method: { type: String, enum: ['mpesa_paybill','mpesa_till','bank'] },
      paybillNumber: String, tillNumber: String, accountNumber: String, bankName: String,
      darajaMode: { type: String, enum: ['sandbox','production'] },
      darajaConsumerKeyEnc: { type: String, select: false },
      darajaConsumerSecretEnc: { type: String, select: false },
      darajaPasskeyEnc: { type: String, select: false },
      darajaConfiguredAt: Date,
    },
  }, { timestamps: true }));
  School.schema.index({ code: 1 }, { unique: true });
  const Membership = model('SchoolMembership', new mongoose.Schema({
    schoolId: { type: O, ref: 'SchoolWorkspace', required: true, index: true },
    userId: { type: O, ref: 'User', required: true, index: true },
    role: { type: String, enum: ['admin','staff','parent'], required: true },
    staffDesignation: { type: String, trim: true, maxlength: 80, default: '' },
    studentNames: { type: [String], default: [] },
    active: { type: Boolean, default: true },
    membershipStatus: { type: String, enum: ['PENDING','ACTIVE','DEACTIVATED'], default: 'ACTIVE', index: true },
  }, { timestamps: true }));
  Membership.schema.index({ schoolId: 1, userId: 1 }, { unique: true });
  // A workspace is not created until a platform reviewer verifies that the school is real.
  const SchoolVerificationRequest = model('SchoolVerificationRequest', new mongoose.Schema({
    requesterId: { type: O, ref: 'User', required: true, index: true },
    schoolName: { type: String, required: true, trim: true, maxlength: 160 },
    proposedCode: { type: String, required: true, trim: true, uppercase: true, maxlength: 24 },
    county: { type: String, required: true, trim: true, maxlength: 80 },
    officialEmail: { type: String, required: true, trim: true, lowercase: true, maxlength: 254 },
    officialPhone: { type: String, required: true, trim: true, maxlength: 24 },
    status: { type: String, enum: ['PENDING','APPROVED','REJECTED'], default: 'PENDING', index: true },
    reviewedBy: { type: O, ref: 'User' },
    reviewedAt: Date,
    reviewNote: { type: String, trim: true, maxlength: 500 },
    schoolId: { type: O, ref: 'SchoolWorkspace' },
  }, { timestamps: true }));
  SchoolVerificationRequest.schema.index({ requesterId: 1, proposedCode: 1, status: 1 });
  const SchoolMessage = model('SchoolMessage', new mongoose.Schema({
    schoolId: { type: O, required: true, index: true },
    senderId: { type: O, ref: 'User', required: true, index: true },
    recipientId: { type: O, index: true },
    audience: { type: String, enum: ['direct','all_parents','all_staff','all_school','school_inbox'], default: 'direct' },
    messageType: { type: String, enum: ['message','conference'], default: 'message', index: true },
    startsAt: { type: Date },
    endsAt: { type: Date },
    location: { type: String, trim: true, maxlength: 300 },
    subject: { type: String, trim: true, maxlength: 160 },
    body: { type: String, required: true, trim: true, maxlength: 5000 },
  }, { timestamps: true }));
  const FeePayment = model('SchoolFeePayment', new mongoose.Schema({
    paymentReference: { type: String, required: true, unique: true, index: true },
    schoolId: { type: O, required: true, index: true },
    parentId: { type: O, required: true, index: true },
    studentName: { type: String, required: true, trim: true, maxlength: 100 },
    studentId: { type: O, ref: 'SchoolStudent', index: true },
    className: { type: String, trim: true, maxlength: 80 },
    academicYear: { type: String, trim: true, maxlength: 40 },
    chargeId: { type: O, ref: 'SchoolStudentCharge', index: true },
    amount: { type: Number, required: true, min: 1, max: 150000 },
    term: { type: String, required: true, trim: true, maxlength: 80 },
    status: { type: String, enum: ['PENDING_STK','PENDING_VERIFICATION','CONFIRMED','FAILED','CANCELLED','REJECTED'], default: 'PENDING_VERIFICATION', index: true },
    paymentMethod: { type: String, enum: ['mpesa_paybill','mpesa_till','mpesa_send_money','bank'] },
    destinationNumber: { type: String, trim: true },
    payerPhone: { type: String, trim: true },
    initiationUncertainAt: Date,
    checkoutRequestId: { type: String, sparse: true, index: true },
    merchantRequestId: { type: String },
    providerName: { type: String, enum: ['daraja-sandbox','daraja-production'] },
    providerShortcode: { type: String },
    providerEndpoint: { type: String, enum: ['https://sandbox.safaricom.co.ke','https://api.safaricom.co.ke'] },
    callbackProcessedAt: Date,
    confirmationSource: { type: String, enum: ['provider_callback','manual_review'] },
    manualVerificationDetails: { type: mongoose.Schema.Types.Mixed, select: false },
    reconciliationAttempts: { type: Number, default: 0 },
    reconciliationClaimedAt: Date,
    nextReconciliationAt: Date,
    reconciliationHistory: { type: [mongoose.Schema.Types.Mixed], default: [] },
    receiptHtml: { type: String, select: false },
    receiptEmailSentTo: { type: [String], default: [] },
    receiptEmailLastError: String,
    mpesaReceipt: { type: String, trim: true, uppercase: true, maxlength: 40 },
    verifiedBy: O,
    verifiedAt: Date,
    receiptEmailClaimedAt: Date,
  }, { timestamps: true }));
  const SchoolDonation = model('SchoolDonation', new mongoose.Schema({
    paymentReference: { type: String, required: true, unique: true, index: true },
    schoolId: { type: O, required: true, index: true },
    donorId: { type: O, ref: 'User', required: true, index: true },
    amount: { type: Number, required: true, min: 1, max: 150000 },
    payerPhone: { type: String, required: true },
    destinationNumber: { type: String, required: true },
    paymentMethod: { type: String, enum: ['mpesa_paybill','mpesa_till'], required: true },
    status: { type: String, enum: ['PENDING_STK','CONFIRMED','FAILED','CANCELLED'], default: 'PENDING_STK', index: true },
    checkoutRequestId: { type: String, sparse: true, index: true },
    merchantRequestId: String,
    providerName: { type: String, enum: ['daraja-sandbox','daraja-production'] },
    providerShortcode: { type: String },
    providerEndpoint: { type: String, enum: ['https://sandbox.safaricom.co.ke','https://api.safaricom.co.ke'] },
    mpesaReceipt: { type: String, trim: true, uppercase: true, maxlength: 40 },
    callbackProcessedAt: Date,
    reconciliationHistory: { type: [mongoose.Schema.Types.Mixed], default: [] },
    initiationUncertainAt: Date,
  }, { timestamps: true }));
  SchoolDonation.schema.index({ schoolId: 1, mpesaReceipt: 1 }, { unique: true, name: 'school_donation_receipt_unique_nonempty_v1', partialFilterExpression: { mpesaReceipt: { $type: 'string' } } });
  FeePayment.schema.index({ schoolId: 1, mpesaReceipt: 1 }, { unique: true, name: 'school_fee_receipt_unique_nonempty_v1', partialFilterExpression: { mpesaReceipt: { $type: 'string' } } });
  FeePayment.schema.index({ checkoutRequestId: 1, merchantRequestId: 1 }, { unique: true, name: 'school_fee_checkout_pair_unique_v1', partialFilterExpression: { checkoutRequestId: { $type: 'string' }, merchantRequestId: { $type: 'string' } } });

  // Fee structures are versioned templates. Issued student charges copy the item
  // list and total so a later edit cannot silently rewrite historical liabilities.
  const SchoolFeeStructure = model('SchoolFeeStructure', new mongoose.Schema({
    schoolId: { type: O, required: true, index: true },
    className: { type: String, required: true, trim: true, maxlength: 80 },
    academicYear: { type: String, required: true, trim: true, maxlength: 40 },
    term: { type: String, required: true, trim: true, maxlength: 80 },
    version: { type: Number, required: true, min: 1 },
    items: [{ code: { type: String, required: true }, description: { type: String, required: true }, amount: { type: Number, required: true, min: 1 } }],
    totalAmount: { type: Number, required: true, min: 1 },
    status: { type: String, enum: ['ACTIVE', 'ARCHIVED'], default: 'ACTIVE', index: true },
    createdBy: { type: O, required: true },
    updatedBy: { type: O, required: true },
    archivedAt: Date,
  }, { timestamps: true }));
  SchoolFeeStructure.schema.index({ schoolId: 1, className: 1, academicYear: 1, term: 1, version: 1 }, { unique: true });
  SchoolFeeStructure.schema.index({ schoolId: 1, className: 1, academicYear: 1, term: 1, status: 1 });

  const SchoolStudentCharge = model('SchoolStudentCharge', new mongoose.Schema({
    schoolId: { type: O, required: true, index: true },
    studentId: { type: O, ref: 'SchoolStudent', required: true, index: true },
    studentName: { type: String, required: true, trim: true, maxlength: 120 },
    admissionNumber: { type: String, required: true, trim: true, maxlength: 40 },
    className: { type: String, required: true, trim: true, maxlength: 80 },
    academicYear: { type: String, required: true, trim: true, maxlength: 40 },
    term: { type: String, required: true, trim: true, maxlength: 80 },
    items: [{ code: { type: String, required: true }, description: { type: String, required: true }, amount: { type: Number, required: true, min: 1 } }],
    totalAmount: { type: Number, required: true, min: 1 },
    credits: { type: Number, default: 0, min: 0 },
    structureId: { type: O, ref: 'SchoolFeeStructure', required: true },
    structureVersion: { type: Number, required: true },
    issuedBy: { type: O, required: true },
    issuedAt: { type: Date, default: Date.now },
    dueAt: { type: Date, default: () => new Date(Date.now() + 30 * 24 * 60 * 60 * 1000) },
  }, { timestamps: true }));
  SchoolStudentCharge.schema.index({ schoolId: 1, studentId: 1, academicYear: 1, term: 1 }, { unique: true });
  SchoolStudentCharge.schema.index({ schoolId: 1, className: 1, academicYear: 1, term: 1 });

  const SchoolStudent = model('SchoolStudent', new mongoose.Schema({
    schoolId: { type: O, required: true, index: true },
    admissionNumber: { type: String, required: true, trim: true, uppercase: true, maxlength: 40 },
    fullName: { type: String, required: true, trim: true, maxlength: 120 },
    className: { type: String, required: true, trim: true, maxlength: 80 },
    guardianName: { type: String, trim: true, maxlength: 120 },
    guardianPhone: { type: String, trim: true, maxlength: 30 },
    guardianEmail: { type: String, trim: true, lowercase: true, maxlength: 180 },
    active: { type: Boolean, default: true },
    // Promotion history makes year-end class changes auditable and prevents a class
    // from being promoted twice for the same academic year.
    promotionHistory: [{
      fromClass: { type: String, required: true, trim: true, maxlength: 80 },
      toClass: { type: String, required: true, trim: true, maxlength: 80 },
      academicYear: { type: String, required: true, trim: true, maxlength: 40 },
      promotedAt: { type: Date, required: true },
      promotedBy: { type: O, ref: 'User', required: true },
    }],
    transferredOutAt: Date,
    transferredOutBy: { type: O, ref: 'User' },
  }, { timestamps: true }));
  SchoolStudent.schema.index({ schoolId: 1, admissionNumber: 1 }, { unique: true });
  const SchoolAdmission = model('SchoolAdmission', new mongoose.Schema({
    schoolId: { type: O, required: true, index: true },
    applicantId: { type: O, ref: 'User', required: true, index: true },
    studentName: { type: String, required: true, trim: true, maxlength: 120 },
    requestedClass: { type: String, required: true, trim: true, maxlength: 80 },
    dateOfBirth: { type: Date },
    guardianName: { type: String, required: true, trim: true, maxlength: 120 },
    guardianPhone: { type: String, required: true, trim: true, maxlength: 30 },
    guardianEmail: { type: String, required: true, trim: true, lowercase: true, maxlength: 180 },
    notes: { type: String, trim: true, maxlength: 1000 },
    followUpAt: Date,
    followUpNote: { type: String, trim: true, maxlength: 500 },
    status: { type: String, enum: ['PENDING','APPROVED','REJECTED'], default: 'PENDING', index: true },
    reviewedBy: { type: O, ref: 'User' },
    reviewedAt: Date,
    studentId: { type: O, ref: 'SchoolStudent' },
    admissionNumber: { type: String, trim: true, uppercase: true, maxlength: 40 },
  }, { timestamps: true }));
  SchoolAdmission.schema.index({ schoolId: 1, applicantId: 1, status: 1 });


  async function deliverSchoolReceipt(paymentId) {
    const payment = await FeePayment.findById(paymentId).select('+receiptHtml');
    if (!payment || payment.status !== 'CONFIRMED') {
      return { sent: false, reason: 'payment_not_confirmed' };
    }
    const student = await SchoolStudent.findOne({
      schoolId: payment.schoolId,
      $expr: { $eq: [{ $toLower: '$fullName' }, String(payment.studentName || '').trim().toLowerCase()] },
    }).select('guardianEmail').lean();
    const parent = await User.findById(payment.parentId).select('email').lean();
    const email = String(student?.guardianEmail || parent?.email || '').trim().toLowerCase();
    if (!/^\S+@\S+\.\S+$/.test(email)) {
      return { sent: false, reason: 'recipient_unavailable' };
    }
    if ((payment.receiptEmailSentTo || []).includes(email)) return { sent: true, duplicate: true };
    const claimedAt=new Date();
    const claim=await FeePayment.updateOne({_id:payment._id,status:'CONFIRMED',receiptEmailSentTo:{$ne:email},$or:[{receiptEmailClaimedAt:{$exists:false}},{receiptEmailClaimedAt:{$lt:new Date(claimedAt.getTime()-120000)}}]},{$set:{receiptEmailClaimedAt:claimedAt}});
    if(claim.modifiedCount!==1){
      const latest=await FeePayment.findById(payment._id).select('receiptEmailSentTo').lean();
      return (latest?.receiptEmailSentTo||[]).includes(email)?{sent:true,duplicate:true}:{sent:false,reason:'delivery_in_progress'};
    }
    const school = await School.findById(payment.schoolId)
      .select('name code paymentProfile.method +receiptStampDataUrl').lean();
    const receiptHtml = payment.receiptHtml || renderSchoolReceipt(school, payment);
    try {
      const result = await emailProvider.sendSchoolFeeReceipt({
        email,
        schoolName: school?.name || 'School',
        studentName: payment.studentName,
        term: payment.term,
        amount: payment.amount,
        receiptNumber: payment.mpesaReceipt || payment.paymentReference,
        paymentReference: payment.paymentReference,
        receiptHtml,
      });
      if (result?.sent !== true) {
        await FeePayment.updateOne({_id:payment._id,status:'CONFIRMED',receiptEmailClaimedAt:claimedAt},{$unset:{receiptEmailClaimedAt:1}});
        return result || { sent: false, reason: 'provider_unavailable' };
      }
      await FeePayment.updateOne(
        { _id: payment._id, status: 'CONFIRMED', receiptEmailSentTo: { $ne: email }, receiptEmailClaimedAt: claimedAt },
        { $addToSet: { receiptEmailSentTo: email }, $unset: { receiptEmailLastError: 1, receiptEmailClaimedAt: 1 } },
      );
      return { sent: true };
    } catch (error) {
      await FeePayment.updateOne({ _id: payment._id, status: 'CONFIRMED', receiptEmailClaimedAt: claimedAt }, {
        $set: { receiptEmailLastError: String(error?.message || 'Receipt email delivery failed').slice(0, 240) },
        $unset: { receiptEmailClaimedAt: 1 },
      });
      return { sent: false, reason: 'delivery_failed' };
    }
  }

  const SchoolAttendance = model('SchoolAttendance', new mongoose.Schema({
    schoolId: { type: O, required: true, index: true },
    studentId: { type: O, ref: 'SchoolStudent', required: true, index: true },
    studentName: { type: String, required: true }, admissionNumber: { type: String, required: true },
    className: { type: String, required: true }, date: { type: Date, required: true },
    status: { type: String, enum: ['present','absent','late','excused'], required: true },
    note: { type: String, trim: true, maxlength: 300 }, markedBy: { type: O, required: true },
  }, { timestamps: true }));
  SchoolAttendance.schema.index({ schoolId: 1, studentId: 1, date: 1 }, { unique: true });

  const SchoolAssessment = model('SchoolAssessment', new mongoose.Schema({
    schoolId: { type: O, required: true, index: true }, studentId: { type: O, ref: 'SchoolStudent', required: true, index: true },
    studentName: { type: String, required: true }, admissionNumber: { type: String, required: true }, className: { type: String, required: true },
    subject: { type: String, required: true, trim: true, maxlength: 80 }, assessment: { type: String, required: true, trim: true, maxlength: 120 },
    term: { type: String, required: true, trim: true, maxlength: 80 },
    gradingMode: { type: String, enum: ['CBC', 'MARKS'], default: 'CBC' },
    learningArea: { type: String, trim: true, maxlength: 80 }, strand: { type: String, trim: true, maxlength: 120 },
    subStrand: { type: String, trim: true, maxlength: 120 }, academicYear: { type: String, trim: true, maxlength: 40 },
    competencyLevel: { type: String, enum: ['EE', 'ME', 'AE', 'BE', 'NE'] },
    score: { type: Number, min: 0, default: null }, outOf: { type: Number, min: 1, default: null },
    teacherNote: { type: String, trim: true, maxlength: 500 }, recordedBy: { type: O, required: true },
  }, { timestamps: true }));
  SchoolAssessment.schema.index({ schoolId: 1, studentId: 1, subject: 1, assessment: 1, term: 1 }, { unique: true });

  function schoolStudentFilter(req) {
    const filter = { schoolId: req.params.schoolId, ...(req.query.includeInactive === 'true' && req.schoolMembership.role === 'admin' ? {} : { active: true }) };
    if (req.schoolMembership.role === 'parent') {
      // Parents and staff see only pupils explicitly linked to their membership.
      // An empty list intentionally matches no student records.
      const names = (req.schoolMembership.studentNames || []).map(x => String(x).trim().toLowerCase()).filter(Boolean);
      filter.$expr = { $in: [{ $toLower: '$fullName' }, names] };
    }
    return filter;
  }


  async function staffVerifiedStudentNames(req) {
    const linkedNames = (req.schoolMembership.studentNames || []).map(name => String(name).trim().toLowerCase()).filter(Boolean);
    const email = String(req.user?.email || '').trim().toLowerCase();
    const phone = String(req.user?.phone || '').replace(/\D/g, '');
    const guardianMatch = [];
    if (email) guardianMatch.push({ guardianEmail: email });
    if (phone.length >= 8) guardianMatch.push({ guardianPhone: { $regex: phone.slice(-8) + '$', $options: 'i' } });
    if (!linkedNames.length || !guardianMatch.length) return [];
    const students = await SchoolStudent.find({ schoolId: req.params.schoolId, active: true, $or: guardianMatch }).select('fullName').lean();
    return [...new Set(students.map(student => String(student.fullName || '').trim().toLowerCase()).filter(name => linkedNames.includes(name)))];
  }

  // Bounded server-side pagination for every school register.
  function pageOptions(req) {
    const page = Math.max(1, Math.min(100000, Number.parseInt(req.query.page, 10) || 1));
    const limit = Math.max(1, Math.min(100, Number.parseInt(req.query.limit, 10) || 20));
    return { page, limit, skip: (page - 1) * limit };
  }

  async function membership(req, schoolId) {
    if (!mongoose.isValidObjectId(schoolId)) return null;
    return Membership.findOne({ schoolId, userId: req.user._id, active: true });
  }
  const requireRole = (...roles) => async (req, res, next) => {
    try {
      const schoolId = req.params.schoolId || req.params.id;
      const member = await membership(req, schoolId);
      if (!member) return res.status(403).json({ error: 'You are not a member of this school' });
      const billingSchool = await School.findById(schoolId).select('billing').lean();
      if (billingSchool?.billing?.billingEnforced === true) {
        const settings = await mongoose.models.WorkspaceBillingSettings?.findOne({key:'global'}).select('gracePeriodDays').lean();
        const status = getWorkspaceBillingStatus(billingSchool, Number(settings?.gracePeriodDays ?? 3));
        if (status.locked) return res.status(402).json({error: 'This school workspace is locked because its setup fee or monthly subscription is unpaid or expired.', code: 'WORKSPACE_BILLING_REQUIRED', billing: status});
      }
      if (!roles.includes(member.role)) return res.status(403).json({ error: 'Your school role cannot perform this action' });
      // A role value alone must never grant control of another person's workspace.
      // Only the account that created the school may use administrator-only actions.
      if (member.role === 'admin' && roles.includes('admin')) {
        const ownsSchool = await School.exists({ _id: schoolId, createdBy: req.user._id });
        if (!ownsSchool) return res.status(403).json({ error: 'Only the school workspace owner can change school settings or administer this workspace.' });
      }
      req.schoolMembership = member;
      return next();
    } catch (error) { return next(error); }
  };

  // Owner-only operational summary. Only confirmed fee payments reduce liabilities.
  app.get('/api/schools/:schoolId/dashboard-summary', auth, requireRole('admin'), async (req, res, next) => {
    try {
      const eatNow = new Date(Date.now() + 3 * 60 * 60 * 1000);
      const startOfDay = new Date(Date.UTC(eatNow.getUTCFullYear(), eatNow.getUTCMonth(), eatNow.getUTCDate()) - 3 * 60 * 60 * 1000);
      const startOfMonth = new Date(Date.UTC(eatNow.getUTCFullYear(), eatNow.getUTCMonth(), 1) - 3 * 60 * 60 * 1000);
      const [activeStudents, admissionsThisMonth, members, staff, attendanceRows, charges, confirmedPayments] = await Promise.all([
        SchoolStudent.countDocuments({ schoolId: req.params.schoolId, active: true }),
        SchoolStudent.countDocuments({ schoolId: req.params.schoolId, createdAt: { $gte: startOfMonth } }),
        Membership.countDocuments({ schoolId: req.params.schoolId, active: true }),
        Membership.countDocuments({ schoolId: req.params.schoolId, active: true, role: 'staff' }),
        SchoolAttendance.aggregate([
          { $match: { schoolId: new O(req.params.schoolId), date: { $gte: startOfDay, $lt: new Date(startOfDay.getTime() + 86400000) } } },
          { $group: { _id: '$status', count: { $sum: 1 } } },
        ]),
        SchoolStudentCharge.find({ schoolId: req.params.schoolId }).select('studentId academicYear term totalAmount credits').lean(),
        FeePayment.find({ schoolId: req.params.schoolId, status: 'CONFIRMED', studentId: { $exists: true, $ne: null } }).select('studentId academicYear term amount status').lean(),
      ]);
      const fees = summarizeSchoolFeeLedger(charges, confirmedPayments);
      const attendance = { present: 0, absent: 0, late: 0, excused: 0, total: 0 };
      for (const row of attendanceRows) {
        if (Object.hasOwn(attendance, row._id)) attendance[row._id] = row.count;
        attendance.total += row.count;
      }
      return res.json({ summary: { activeStudents, admissionsThisMonth, members, staff, attendance, fees, generatedAt: new Date().toISOString() } });
    } catch (error) { return next(error); }
  });

  // Owner-only school operations feed. Every query is scoped to the authenticated owner's school.
  app.get('/api/schools/:schoolId/operations', auth, requireRole('admin'), async (req, res, next) => {
    try {
      const schoolId = req.params.schoolId;
      const start = new Date(Date.now() - 90 * 24 * 60 * 60 * 1000);
      const [school, students, charges, confirmedPayments, todayRows, pendingMembers, recentStudents, recentPayments, pendingAdmissions] = await Promise.all([
        School.findOne({ _id: schoolId, createdBy: req.user._id }).select('name code classNames officialPhone').lean(),
        SchoolStudent.find({ schoolId, active: true }).select('admissionNumber fullName className guardianName guardianPhone guardianEmail').lean(),
        SchoolStudentCharge.find({ schoolId }).select('studentId studentName admissionNumber className academicYear term totalAmount credits issuedAt dueAt').lean(),
        FeePayment.find({ schoolId, status: 'CONFIRMED', studentId: { $exists: true, $ne: null } }).select('studentId studentName className academicYear term amount paymentReference mpesaReceipt createdAt').lean(),
        SchoolAttendance.find({ schoolId, date: { $gte: new Date(new Date().setHours(0,0,0,0)) } }).select('studentId className status date').lean(),
        Membership.countDocuments({ schoolId, role: { $in: ['staff','parent'] }, $or:[{ membershipStatus:'PENDING' },{ active:false, membershipStatus:{ $exists:false } }] }),
        SchoolStudent.find({ schoolId }).sort({ updatedAt: -1 }).limit(8).select('fullName admissionNumber className createdAt updatedAt').lean(),
        FeePayment.find({ schoolId, status: 'CONFIRMED' }).sort({ verifiedAt: -1, updatedAt: -1 }).limit(8).select('studentName className amount paymentReference mpesaReceipt status createdAt verifiedAt').lean(),
        SchoolAdmission.find({ schoolId, status: 'PENDING' }).sort({ createdAt: -1 }).limit(8).select('studentName requestedClass guardianName guardianPhone guardianEmail notes followUpAt followUpNote createdAt').lean(),
      ]);
      if (!school) return res.status(404).json({ error: 'School not found.' });
      const todayIds = new Set(todayRows.map(row => String(row.studentId)));
      const classNames = [...new Set([...(school.classNames || []), ...students.map(s => s.className)].map(x => String(x || '').trim()).filter(Boolean))].sort();
      const classesMissingAttendance = classNames.filter(className => {
        const classStudents = students.filter(student => student.className === className);
        return classStudents.length > 0 && classStudents.some(student => !todayIds.has(String(student._id)));
      }).map(className => ({ className, missing: students.filter(s => s.className === className && !todayIds.has(String(s._id))).length }));
      const incompleteStudents = students.filter(s => !s.guardianName || !s.guardianPhone || !s.guardianEmail).slice(0, 20).map(s => ({
        name: s.fullName, admissionNumber: s.admissionNumber, className: s.className,
        missing: [!s.guardianName && 'guardian name', !s.guardianPhone && 'guardian phone', !s.guardianEmail && 'guardian email'].filter(Boolean),
      }));
      const paymentsByPeriod = new Map();
      for (const payment of confirmedPayments) {
        const key = [String(payment.studentId), String(payment.academicYear || ''), String(payment.term || '')].join('|');
        paymentsByPeriod.set(key, (paymentsByPeriod.get(key) || 0) + Number(payment.amount || 0));
      }
      const balancesByStudent = new Map();
      for (const charge of charges) {
        const id = String(charge.studentId);
        const periodKey = [id, String(charge.academicYear || ''), String(charge.term || '')].join('|');
        const charged = Math.max(0, Number(charge.totalAmount || 0) - Number(charge.credits || 0));
        const paid = paymentsByPeriod.get(periodKey) || 0;
        const previous = balancesByStudent.get(id) || { charged: 0, paid: 0, balance: 0, overdueBalance: 0 };
        previous.charged += charged;
        previous.paid += Math.min(charged, paid);
        previous.balance += Math.max(0, charged - paid);
        const dueAt = charge.dueAt ? new Date(charge.dueAt) : new Date(new Date(charge.issuedAt || Date.now()).getTime() + 30 * 24 * 60 * 60 * 1000);
        if (dueAt < new Date()) previous.overdueBalance += Math.max(0, charged - paid);
        balancesByStudent.set(id, previous);
      }
      const studentBalances = students.map(student => {
        const totals = balancesByStudent.get(String(student._id)) || { charged: 0, paid: 0, balance: 0 };
        return { name: student.fullName, admissionNumber: student.admissionNumber, className: student.className, ...totals };
      }).filter(s => s.balance > 0).sort((a,b) => b.balance-a.balance).slice(0,20);
      const activity = [
        ...recentStudents.map(s => ({ type: 'student', title: s.fullName, detail: s.admissionNumber + ' · ' + s.className, at: s.updatedAt || s.createdAt })),
        ...recentPayments.map(p => ({ type: 'payment', title: 'Confirmed payment · KSh ' + Number(p.amount || 0).toLocaleString('en-KE'), detail: p.studentName + ' · ' + (p.mpesaReceipt || p.paymentReference), at: p.verifiedAt || p.createdAt })),
      ].sort((a,b) => new Date(b.at || 0)-new Date(a.at || 0)).slice(0,12);
      return res.json({ operations: {
        generatedAt: new Date().toISOString(),
        incompleteStudents, classesMissingAttendance, studentsWithBalances: studentBalances,
        pendingMemberships: pendingMembers,
        pendingAdmissions: pendingAdmissions.map(a => ({ id:String(a._id), studentName:a.studentName, requestedClass:a.requestedClass, guardianName:a.guardianName, guardianPhone:a.guardianPhone, guardianEmail:a.guardianEmail, notes:a.notes || '', followUpAt:a.followUpAt || null, followUpNote:a.followUpNote || '', createdAt:a.createdAt })),
        recentPayments: recentPayments.map(p => ({ studentName: p.studentName, className: p.className || '', amount: p.amount, reference: p.mpesaReceipt || p.paymentReference, at: p.verifiedAt || p.createdAt })),
        activity,
        classCount: classNames.length,
        attendanceMarked: todayRows.length,
        attendanceExpected: students.length,
        balanceCount: studentBalances.length,
        balancesTotal: studentBalances.reduce((sum,s) => sum+s.balance,0),
        overdueBalances: studentBalances.filter(s => s.overdueBalance > 0).map(s => ({ name:s.name, className:s.className, balance:s.overdueBalance })).slice(0,20),
        monthlyCollections: [...new Set(confirmedPayments.map(p => {
          const date = new Date(p.verifiedAt || p.createdAt);
          return Number.isNaN(date.getTime()) ? '' : date.toISOString().slice(0,7);
        }).filter(Boolean))].sort().slice(-6).map(month => ({
          month,
          confirmedAmount: confirmedPayments.filter(p => new Date(p.verifiedAt || p.createdAt).toISOString().slice(0,7) === month).reduce((sum,p) => sum + Number(p.amount || 0),0),
        })),
        classCollections: [...new Set(charges.map(c => String(c.className || '').trim()).filter(Boolean))].map(className => {
          const classCharges = charges.filter(c => String(c.className || '').trim() === className);
          const charged = classCharges.reduce((sum,c) => sum + Math.max(0,Number(c.totalAmount || 0)-Number(c.credits || 0)),0);
          const paid = confirmedPayments.filter(p => String(p.className || '').trim() === className).reduce((sum,p) => sum + Number(p.amount || 0),0);
          return { className, charged, paid, outstanding:Math.max(0,charged-paid), collectionRate:charged > 0 ? Math.round(paid/charged*1000)/10 : 0 };
        }).sort((a,b) => b.outstanding-a.outstanding),
      }});
    } catch (error) { return next(error); }
  });

  // Downloadable owner reports. Output is CSV so it opens in Excel, Sheets and Numbers.
  app.get('/api/schools/:schoolId/reports/:reportType', auth, requireRole('admin'), async (req, res, next) => {
    try {
      const schoolId = req.params.schoolId;
      const type = String(req.params.reportType || '').toLowerCase();
      if (!['students','attendance','fees','admissions'].includes(type)) return res.status(400).json({ error: 'Unsupported school report.' });
      const csvCell = value => '"' + String(value ?? '').replace(/"/g, '""') + '"';
      let rows = [];
      if (type === 'students') {
        const docs = await SchoolStudent.find({ schoolId }).sort({ className: 1, fullName: 1 }).select('admissionNumber fullName className guardianName guardianPhone guardianEmail active createdAt transferredOutAt').lean();
        rows = [['Admission number','Student','Class','Guardian','Guardian phone','Guardian email','Active','Registered','Transferred out'], ...docs.map(s => [s.admissionNumber,s.fullName,s.className,s.guardianName,s.guardianPhone,s.guardianEmail,s.active ? 'Yes':'No',s.createdAt?.toISOString?.() || '',s.transferredOutAt?.toISOString?.() || ''])];
      } else if (type === 'admissions') {
        const docs = await SchoolAdmission.find({ schoolId }).sort({ createdAt: -1 }).lean();
        rows = [['Student','Requested class','Guardian','Guardian phone','Guardian email','Status','Applied','Follow-up date','Follow-up note','Admission number'], ...docs.map(a => [a.studentName,a.requestedClass,a.guardianName,a.guardianPhone,a.guardianEmail,a.status,a.createdAt?.toISOString?.() || '',a.followUpAt?.toISOString?.() || '',a.followUpNote || '',a.admissionNumber || ''])];
      } else if (type === 'attendance') {
        const from = new Date(Date.now() - 90 * 86400000);
        const docs = await SchoolAttendance.find({ schoolId, date: { $gte: from } }).sort({ date: -1, className: 1 }).select('date className admissionNumber studentName status note').lean();
        rows = [['Date','Class','Admission number','Student','Status','Note'], ...docs.map(a => [a.date?.toISOString?.() || '',a.className,a.admissionNumber,a.studentName,a.status,a.note])];
      } else {
        const [charges, payments] = await Promise.all([
          SchoolStudentCharge.find({ schoolId }).select('studentId studentName admissionNumber className academicYear term totalAmount credits').lean(),
          FeePayment.find({ schoolId, status: 'CONFIRMED' }).select('studentId studentName className academicYear term amount paymentReference mpesaReceipt status').lean(),
        ]);
        const totals = new Map();
        const periodKey = (studentId, year, term) => [String(studentId), String(year || ''), String(term || '')].join('|');
        for (const c of charges) {
          const k = periodKey(c.studentId, c.academicYear, c.term);
          const v = totals.get(k) || { name:c.studentName, admission:c.admissionNumber, className:c.className, year:c.academicYear, term:c.term, charged:0, paid:0 };
          v.charged += Math.max(0, Number(c.totalAmount || 0)-Number(c.credits || 0));
          totals.set(k,v);
        }
        for (const p of payments) {
          const v = totals.get(periodKey(p.studentId, p.academicYear, p.term));
          if (v) v.paid += Number(p.amount || 0);
        }
        rows = [['Student','Admission number','Class','Academic year','Term','Charged KSh','Confirmed paid KSh','Balance KSh'], ...[...totals.values()].map(v => [v.name,v.admission,v.className,v.year,v.term,v.charged,v.paid,Math.max(0,v.charged-v.paid)])];
      }
      const csv = rows.map(row => row.map(csvCell).join(',')).join('\r\n');
      res.setHeader('Content-Type','text/csv; charset=utf-8');
      res.setHeader('Content-Disposition','attachment; filename="school-' + type + '-report.csv"');
      return res.json({ report: { type, filename: 'school-' + type + '-report.csv', csv: '\uFEFF' + csv } });
    } catch (error) { return next(error); }
  });

  function isSchoolVerificationAdmin(req) {
    const allowed = String(process.env.SCHOOL_VERIFICATION_ADMIN_EMAILS || '')
      .split(',').map(value => value.trim().toLowerCase()).filter(Boolean);
    const email = String(req.user?.email || '').trim().toLowerCase();
    return req.user?.role === 'admin' || (allowed.length > 0 && email.length > 0 && allowed.includes(email));
  }

  // Anyone may request verification, but a request alone never creates a workspace.
  app.post('/api/schools/verification-requests', auth, async (req, res, next) => {
    try {
      const schoolName = String(req.body?.schoolName || '').trim();
      const proposedCode = String(req.body?.proposedCode || '').trim().toUpperCase();
      const county = String(req.body?.county || '').trim();
      const officialEmail = String(req.body?.officialEmail || '').trim().toLowerCase();
      const officialPhone = String(req.body?.officialPhone || '').trim();
      if (!schoolName || schoolName.length > 160 || !/^[A-Z0-9-]{3,24}$/.test(proposedCode) ||
          !county || county.length > 80 || !/^\S+@\S+\.\S+$/.test(officialEmail) ||
          officialEmail.length > 254 || !/^[+0-9() -]{9,24}$/.test(officialPhone)) {
        return res.status(400).json({ error: 'Enter the school name, proposed code, county, official school email and phone number.' });
      }
      if (await School.exists({ code: proposedCode })) return res.status(409).json({ error: 'A workspace already uses that school code. Contact support if it belongs to your school.' });
      const requesterPendingCount = await SchoolVerificationRequest.countDocuments({ requesterId: req.user._id, status: 'PENDING' });
      if (requesterPendingCount >= 3) return res.status(429).json({ error: 'You already have three pending school verification requests. Wait for review before submitting another.' });
      const pending = await SchoolVerificationRequest.findOne({ proposedCode, status: 'PENDING' });
      if (pending) return res.status(409).json({ error: 'A verification request for that school code is already pending.' });
      const request = await SchoolVerificationRequest.create({
        requesterId: req.user._id, schoolName, proposedCode, county, officialEmail, officialPhone,
      });
      return res.status(202).json({ request: { id: String(request._id), schoolName, proposedCode, county, status: request.status, createdAt: request.createdAt },
        message: 'Request received. The workspace will not be created until Chatify verifies the school.' });
    } catch (error) {
      if (error?.code === 11000) return res.status(409).json({ error: 'A request for this school code already exists.' });
      return next(error);
    }
  });

  app.get('/api/schools/verification-requests', auth, async (req, res, next) => {
    try {
      const filter = isSchoolVerificationAdmin(req)
        ? { status: 'PENDING' }
        : { requesterId: req.user._id };
      const requests = await SchoolVerificationRequest.find(filter).sort({ createdAt: -1 }).limit(100).lean();
      return res.json({ requests: requests.map(item => ({
        id: String(item._id), schoolName: item.schoolName, proposedCode: item.proposedCode,
        county: item.county, officialEmail: item.officialEmail, officialPhone: item.officialPhone,
        status: item.status, reviewNote: item.reviewNote || '', createdAt: item.createdAt,
      })), reviewer: isSchoolVerificationAdmin(req) });
    } catch (error) { return next(error); }
  });

  app.post('/api/schools/verification-requests/:requestId/review', auth, async (req, res, next) => {
    try {
      if (!isSchoolVerificationAdmin(req)) return res.status(403).json({ error: 'Only an authorized Chatify school-verification reviewer can approve or reject schools.' });
      const decision = String(req.body?.decision || '').toUpperCase();
      const reviewNote = String(req.body?.reviewNote || '').trim().slice(0, 500);
      if (!['APPROVE', 'REJECT'].includes(decision)) return res.status(400).json({ error: 'Choose APPROVE or REJECT.' });
      const request = await SchoolVerificationRequest.findOne({ _id: req.params.requestId, status: 'PENDING' });
      if (!request) return res.status(404).json({ error: 'Pending school verification request not found.' });
      if (decision === 'REJECT') {
        request.status = 'REJECTED'; request.reviewedBy = req.user._id;
        request.reviewedAt = new Date(); request.reviewNote = reviewNote || 'School identity could not be verified.';
        await request.save();
        return res.json({ status: request.status, message: 'Request rejected. No school workspace was created.' });
      }
      if (await School.exists({ code: request.proposedCode })) return res.status(409).json({ error: 'That school code has already been registered. Ask the requester to submit a new request.' });
      const school = await School.create({ name: request.schoolName, code: request.proposedCode, officialPhone: request.officialPhone, createdBy: request.requesterId, billing: {billingEnforced: true, setupFeePaid: false, subscriptionExpiresAt: null, status: 'SETUP_PAYMENT_REQUIRED'} });
      await Membership.create({ schoolId: school._id, userId: request.requesterId, role: 'admin' });
      request.status = 'APPROVED'; request.reviewedBy = req.user._id; request.reviewedAt = new Date();
      request.reviewNote = reviewNote; request.schoolId = school._id;
      await request.save();
      return res.json({ status: request.status, school: { id: String(school._id), name: school.name, code: school.code }, message: 'School verified and workspace created.' });
    } catch (error) {
      if (error?.code === 11000) return res.status(409).json({ error: 'That school code is already in use. No duplicate workspace was created.' });
      return next(error);
    }
  });

  // Legacy direct creation is disabled to stop unverified or fabricated schools.
  // Only an approved verification request may create a production workspace.
  app.post('/api/schools', auth, async (_req, res) => {
    return res.status(403).json({ error: 'School workspaces require verification first. Submit a school verification request instead.' });
  });

  // Public directory exposes only verified workspace names and public codes.
  // Discovery never grants membership; invitation checks remain mandatory.
  app.get('/api/schools/directory', async (req, res, next) => {
    try {
      const query = String(req.query.q || '').trim().slice(0, 100);
      if (query.length < 2) return res.json({ schools: [] });
      const safe = query.replace(/[^a-z0-9\s'-]/gi, ' ').replace(/\s+/g, ' ').trim();
      const approved = await SchoolVerificationRequest.find({ status: 'APPROVED', schoolId: { $exists: true, $ne: null } }).select('schoolId').lean();
      const verifiedIds = approved.map(item => item.schoolId);
      if (!verifiedIds.length) return res.json({ schools: [] });
      const schools = await School.find({ _id: { $in: verifiedIds }, name: { $regex: safe, $options: 'i' } })
        .select('name code').sort({ name: 1 }).limit(20).lean();
      return res.json({ schools: schools.map(s => ({ id: String(s._id), name: s.name, code: s.code })) });
    } catch (error) { return next(error); }
  });

  app.get('/api/schools/public/:code', async (req, res, next) => {
    try {
      const code = String(req.params.code || '').trim().toUpperCase();
      if (!/^[A-Z0-9-]{3,24}$/.test(code)) return res.status(404).json({ error: 'School not found.' });
      const verification = await SchoolVerificationRequest.findOne({ proposedCode: code, status: 'APPROVED' })
        .select('schoolId county officialEmail officialPhone').sort({ reviewedAt: -1 }).lean();
      if (!verification?.schoolId) return res.status(404).json({ error: 'School not found.' });
      const school = await School.findOne({ _id: verification.schoolId, code }).select('name code officialPhone').lean();
      if (!school) return res.status(404).json({ error: 'School not found.' });
      return res.json({ school: { id:String(school._id), name: school.name, code: school.code, county: verification.county || '',
        officialEmail: verification.officialEmail || '', officialPhone: school.officialPhone || verification.officialPhone || '' } });
    } catch (error) { return next(error); }
  });

  app.get('/api/schools', auth, async (req, res, next) => {
    try {
      const memberships = await Membership.find({ userId: req.user._id, active: true }).lean();
      const ids = memberships.map(m => m.schoolId);
      const schools = await School.find({ _id: { $in: ids } }).select('+staffInviteCode name code officialPhone createdBy paymentProfile.method paymentProfile.paybillNumber paymentProfile.tillNumber paymentProfile.accountNumber paymentProfile.bankName paymentProfile.darajaMode paymentProfile.darajaConfiguredAt').lean();
      // Older workspaces created before staff invitation codes existed receive one lazily
      // when an administrator opens the workspace; only admins ever receive it in responses.
      for (const school of schools) {
        const member = memberships.find(m => String(m.schoolId) === String(school._id));
        if (member?.role === 'admin' && !school.staffInviteCode) {
          const generated = randomUUID().replace(/-/g, '').slice(0, 16).toUpperCase();
          const updated = await School.findOneAndUpdate(
            { _id: school._id, $or: [{ staffInviteCode: { $exists: false } }, { staffInviteCode: null }] },
            { $set: { staffInviteCode: generated } },
            { new: true }
          ).select('+staffInviteCode').lean();
          school.staffInviteCode = updated?.staffInviteCode || generated;
        }
      }
      return res.json({ schools: schools.map(s => ({ id: String(s._id), name: s.name, code: s.code, officialPhone: s.officialPhone || '', role: memberships.find(m => String(m.schoolId) === String(s._id))?.role, isOwner: String(s.createdBy) === String(req.user._id), staffInviteCode: memberships.find(m => String(m.schoolId) === String(s._id))?.role === 'admin' ? s.staffInviteCode : undefined, paymentProfile: s.paymentProfile?.method ? { method: s.paymentProfile.method, paybillNumber: s.paymentProfile.paybillNumber, tillNumber: s.paymentProfile.tillNumber, accountNumber: s.paymentProfile.accountNumber, bankName: s.paymentProfile.bankName, darajaMode: s.paymentProfile.darajaMode, darajaConfigured: Boolean(s.paymentProfile.darajaConfiguredAt) } : null })) });
    } catch (error) { return next(error); }
  });

  // Authenticated parents and staff may join using the school's invite code. The role is
  // restricted to parent/staff; school administrator privileges can never be self-assigned.
  app.post('/api/schools/join', auth, async (req, res, next) => {
    try {
      const code = String(req.body?.code || '').trim().toUpperCase();
      const role = String(req.body?.role || '');
      const staffDesignation = role === 'staff' ? String(req.body?.staffDesignation || '').trim() : '';
      const studentNames = Array.isArray(req.body?.studentNames)
        ? [...new Set(req.body.studentNames.map(x => String(x).trim()).filter(Boolean))].slice(0, 10)
        : [];
      if (!code || code.length > 40 || !['parent', 'staff'].includes(role)) {
        return res.status(400).json({ error: 'Enter the school invite code and choose Parent or Staff.' });
      }
      if (role === 'staff' && !['Teacher','Class teacher','Subject teacher','Head teacher','Cook','Cleaner','Other staff'].includes(staffDesignation)) {
        return res.status(400).json({ error: 'Choose your staff role / designation.' });
      }
      if (studentNames.length === 0) {
        return res.status(400).json({ error: 'Parents and staff must enter at least one linked student name. Use the exact registered student name(s) supplied by the school office.' });
      }
      const school = await School.findOne({ code }).select('+staffInviteCode _id name code').lean();
      if (!school) return res.status(404).json({ error: 'No school was found for that code. Check the code with the school office.' });
      if (String(school.createdBy) === String(req.user._id)) {
        return res.status(409).json({ error: 'You own this school workspace already. Select it from Your school instead of joining it again.' });
      }
      if (role === 'staff' && (!school.staffInviteCode || String(req.body?.staffInviteCode || '').trim().toUpperCase() !== school.staffInviteCode)) {
        return res.status(403).json({ error: 'A separate staff invitation code is required. Request it from the school administrator.' });
      }
      const existing = await Membership.findOne({ schoolId: school._id, userId: req.user._id });
      if (existing?.active) return res.status(200).json({ school: { id:String(school._id), name:school.name, code:school.code }, member:{ id:String(existing._id), role:existing.role, active:true }, message:'You are already an active member of this school.' });
      const member = await Membership.findOneAndUpdate(
        { schoolId: school._id, userId: req.user._id },
        { $set: { role, staffDesignation, studentNames, active: false, membershipStatus:'PENDING' } },
        { upsert: true, new: true, runValidators: true }
      );
      return res.status(202).json({ school: { id: String(school._id), name: school.name, code: school.code }, member: { id: String(member._id), role: member.role, staffDesignation: member.staffDesignation, studentNames: member.studentNames, active:false }, message:'Membership request submitted. School administrators must approve access before school records become available.' });
    } catch (error) { return next(error); }
  });

  app.post('/api/schools/:schoolId/members', auth, requireRole('admin'), async (req, res, next) => {
    try {
      const email = String(req.body?.email || '').trim().toLowerCase();
      const role = String(req.body?.role || '');
      const staffDesignation = role === 'staff' ? String(req.body?.staffDesignation || '').trim() : '';
      const studentNames = Array.isArray(req.body?.studentNames) ? req.body.studentNames.map(x => String(x).trim()).filter(Boolean).slice(0, 10) : [];
      if (!/^\S+@\S+\.\S+$/.test(email) || !['staff','parent'].includes(role)) return res.status(400).json({ error: 'Enter a valid existing account email and choose staff or parent' });
      if (role === 'staff' && !['Teacher','Class teacher','Subject teacher','Head teacher','Cook','Cleaner','Other staff'].includes(staffDesignation)) return res.status(400).json({ error: 'Choose a valid staff role / designation' });
      const user = await User.findOne({ email }).select('_id name email');
      if (!user) return res.status(404).json({ error: 'Create or invite the user to Chatify before adding them to this school' });
      const member = await Membership.findOneAndUpdate({ schoolId: req.params.schoolId, userId: user._id }, { $set: { role, staffDesignation, studentNames, active: true, membershipStatus:'ACTIVE' } }, { upsert: true, new: true, runValidators: true });
      return res.status(200).json({ member: { id: String(member._id), userId: String(user._id), name: user.name, email: user.email, role: member.role, staffDesignation: member.staffDesignation, studentNames: member.studentNames } });
    } catch (error) { return next(error); }
  });

  app.get('/api/schools/:schoolId/members', auth, requireRole('admin','staff','parent'), async (req, res, next) => {
    try {
      const page = pageOptions(req);
      const q = String(req.query.q || '').trim().slice(0, 120);
      const filter = { schoolId: req.params.schoolId, ...(req.query.includeInactive === 'true' && req.schoolMembership.role === 'admin' ? {} : { active: true }) };
      // Non-admin members must not browse the other families' directory entries.
      if (['parent', 'staff'].includes(req.schoolMembership.role)) filter.role = { $in: ['admin','staff'] };
      if (req.query.role && ['admin','staff','parent'].includes(String(req.query.role)) && req.schoolMembership.role === 'admin') {
        filter.role = String(req.query.role);
      }
      if (q) {
        const safe = q.replace(/[.*+?^${}()|[\]\\]/g, (match) => `\\${match}`);
        const users = await User.find({
          $or: [{ name: { $regex: safe, $options: 'i' } }, { email: { $regex: safe, $options: 'i' } }],
        }).select('_id').limit(500).lean();
        filter.userId = { $in: users.map(user => user._id) };
      }
      const [rows, total] = await Promise.all([
        Membership.find(filter).sort({ createdAt: -1 }).skip(page.skip).limit(page.limit).populate('userId', 'name email').lean(),
        Membership.countDocuments(filter),
      ]);
      return res.json({ members: rows.filter(x => x.userId).map(x => ({ id: String(x._id), userId: String(x.userId._id), name: x.userId.name, email: x.userId.email, role: x.role, staffDesignation: x.staffDesignation, studentNames: x.studentNames, active:x.active, membershipStatus:x.membershipStatus || (x.active ? 'ACTIVE' : 'DEACTIVATED') })), total, page: page.page, limit: page.limit });
    } catch (error) { return next(error); }
  });

  // School owners can link or correct pupils for a parent or staff member.
  // This affects only school membership visibility, never the user's global Chatify account.
  app.put('/api/schools/:schoolId/members/:memberId/student-info', auth, requireRole('admin'), async (req, res, next) => {
    try {
      const rawNames = req.body?.studentNames;
      if (!Array.isArray(rawNames) || rawNames.length === 0 || rawNames.length > 10) {
        return res.status(400).json({ error: 'Enter between 1 and 10 linked student names.' });
      }
      const studentNames = [...new Set(rawNames.map(value => String(value ?? '').trim()).filter(Boolean))];
      if (studentNames.length === 0 || studentNames.some(name => name.length > 100)) {
        return res.status(400).json({ error: 'Each linked student name must contain 1–100 characters.' });
      }
      const registeredCount = await SchoolStudent.countDocuments({
        schoolId: req.params.schoolId, active: true,
        $expr: { $in: [{ $toLower: '$fullName' }, studentNames.map(name => name.toLowerCase())] },
      });
      if (registeredCount !== studentNames.length) {
        return res.status(400).json({ error: 'Every linked pupil must exist in the active school register before access is granted.' });
      }
      if (!mongoose.isValidObjectId(req.params.memberId)) {
        return res.status(400).json({ error: 'Invalid school member.' });
      }
      const member = await Membership.findOneAndUpdate(
        { _id: req.params.memberId, schoolId: req.params.schoolId, role: { $in: ['parent', 'staff'] }, active: true },
        { $set: { studentNames } },
        { new: true, runValidators: true }
      ).populate('userId', 'name email');
      if (!member) return res.status(404).json({ error: 'Active parent/staff membership was not found in this school.' });
      return res.json({
        member: {
          id: String(member._id),
          userId: String(member.userId?._id || member.userId),
          name: member.userId?.name,
          email: member.userId?.email,
          role: member.role,
          studentNames: member.studentNames,
        },
        message: 'Linked pupil information updated.',
      });
    } catch (error) { return next(error); }
  });

  app.get('/api/schools/:schoolId/receipt-settings', auth, requireRole('admin','staff','parent'), async (req, res, next) => {
    try {
      const school = await School.findById(req.params.schoolId).select('+receiptStampDataUrl').lean();
      if (!school) return res.status(404).json({ error: 'School not found' });
      return res.json({ receiptStampDataUrl: school.receiptStampDataUrl || '' });
    } catch (error) { return next(error); }
  });

  app.put('/api/schools/:schoolId/receipt-settings', auth, requireRole('admin'), async (req, res, next) => {
    try {
      const stampDataUrl = String(req.body?.receiptStampDataUrl || '').trim();
      if (stampDataUrl && (!/^data:image\/jpeg;base64,[A-Za-z0-9+/=\r\n]+$/.test(stampDataUrl) || stampDataUrl.length > 950000)) {
        return res.status(400).json({ error: 'Upload a JPEG school stamp smaller than 700 KB.' });
      }
      await School.updateOne({ _id: req.params.schoolId }, { $set: { receiptStampDataUrl: stampDataUrl } });
      return res.json({ receiptStampConfigured: Boolean(stampDataUrl), message: stampDataUrl ? 'School receipt stamp saved.' : 'School receipt stamp removed.' });
    } catch (error) { return next(error); }
  });

  app.put('/api/schools/:schoolId/payment-profile', auth, requireRole('admin'), async (req, res, next) => {
    try {
      const profile = normalizeSchoolPaymentProfile(req.body || {});
      const update = { ...profile };
      if (profile.method !== 'bank') {
        const mode = String(req.body?.darajaMode || (process.env.NODE_ENV === 'production' ? 'production' : 'sandbox'));
        if (!['sandbox','production'].includes(mode)) return res.status(400).json({ error: 'Choose sandbox or production Daraja environment' });
        if (process.env.NODE_ENV === 'production' && mode === 'sandbox' && !isSandboxAllowedInProduction()) return res.status(400).json({ error: 'Production school sandbox payments require MPESA_ALLOW_SANDBOX_IN_PRODUCTION=true' });
        const consumerKey = String(req.body?.darajaConsumerKey || '').trim();
        const consumerSecret = String(req.body?.darajaConsumerSecret || '').trim();
        const passkey = String(req.body?.darajaPasskey || '').trim();
        if (!consumerKey || !consumerSecret || !passkey) return res.status(400).json({ error: 'Enter this school’s Daraja consumer key, consumer secret and shortcode passkey. These are encrypted before storage.' });
        const callbackUrl = schoolCallbackUrl();
        createDarajaProvider({ mode, consumerKey, consumerSecret, shortcode: profile.method === 'mpesa_paybill' ? profile.paybillNumber : profile.tillNumber, passkey, callbackUrl, transactionType: profile.method === 'mpesa_till' ? 'CustomerBuyGoodsOnline' : 'CustomerPayBillOnline' });
        update.darajaMode = mode;
        update.darajaConsumerKeyEnc = encryptSchoolSecret(consumerKey);
        update.darajaConsumerSecretEnc = encryptSchoolSecret(consumerSecret);
        update.darajaPasskeyEnc = encryptSchoolSecret(passkey);
        update.darajaConfiguredAt = new Date();
      }
      await School.updateOne({ _id: req.params.schoolId }, { $set: { paymentProfile: update } });
      return res.json({ paymentProfile: { ...profile, darajaConfigured: profile.method !== 'bank' && Boolean(update.darajaConfiguredAt), darajaMode: update.darajaMode || null }, note: profile.method === 'bank' ? 'Bank destination saved. Bank payments require school staff verification.' : 'School-specific Daraja credentials encrypted and saved. M-Pesa STK Push is enabled for this school.' });
    } catch (error) { if (error instanceof Error && !error.name.startsWith('Mongo')) return res.status(400).json({ error: error.message }); return next(error); }
  });

  app.post('/api/schools/:schoolId/messages', auth, requireRole('admin','staff','parent'), async (req, res, next) => {
    try {
      const body = String(req.body?.body || '').trim();
      const messageType = req.body?.messageType === 'conference' ? 'conference' : 'message';
      const startsAt = messageType === 'conference' ? new Date(req.body?.startsAt) : null;
      const endsAt = messageType === 'conference' ? new Date(req.body?.endsAt) : null;
      const location = String(req.body?.location || '').trim().slice(0, 300);
      const destination = resolveSchoolMessageDestination(req.schoolMembership.role, req.body?.audience, req.body?.recipientId);
      if (!body || body.length > 5000) return res.status(400).json({ error: 'Message must contain 1–5000 characters' });
      if (messageType === 'conference') {
        if (req.schoolMembership.role !== 'admin') return res.status(403).json({ error: 'Only school administrators can publish scheduled events' });
        if (!['all_parents', 'all_staff', 'all_school'].includes(String(req.body?.audience))) return res.status(400).json({ error: 'Choose parents, staff or the whole school as the event audience' });
        if (!String(req.body?.subject || '').trim() || String(req.body.subject).trim().length > 160 ||
            !Number.isFinite(startsAt.getTime()) || !Number.isFinite(endsAt.getTime()) ||
            startsAt <= new Date() || endsAt <= startsAt) {
          return res.status(400).json({ error: 'Enter an event title and valid future start/end times' });
        }
      }
      if (destination.error) {
        const status = ['parent', 'staff'].includes(req.schoolMembership.role) ? 403 : 400;
        return res.status(status).json({ error: destination.error });
      }
      const audience = destination.audience;
      const recipientId = destination.recipientId;
      if (audience === 'direct') {
        if (!mongoose.isValidObjectId(recipientId)) return res.status(400).json({ error: 'Choose a recipient' });
        const target = await Membership.findOne({ schoolId: req.params.schoolId, userId: recipientId, active: true });
        if (!target) return res.status(404).json({ error: 'Recipient is not a member of this school' });
        if (req.schoolMembership.role === 'parent' && !['admin','staff'].includes(target.role)) return res.status(403).json({ error: 'Parents may contact school administrators or staff only' });
      }
      const message = await SchoolMessage.create({
        schoolId: req.params.schoolId,
        senderId: req.user._id,
        recipientId: audience === 'direct' ? recipientId : undefined,
        audience,
        messageType,
        ...(messageType === 'conference' ? { startsAt, endsAt, location } : {}),
        subject: String(req.body?.subject || '').trim().slice(0,160),
        body,
      });
      return res.status(201).json({ message });
    } catch (error) { return next(error); }
  });

  app.get('/api/schools/:schoolId/messages', auth, requireRole('admin','staff','parent'), async (req, res, next) => {
    try {
      const member = req.schoolMembership;
      const visibility = member.role === 'parent'
        ? { $or: [{ audience: 'all_parents' }, { audience: 'all_school' }, { senderId: req.user._id }, { recipientId: req.user._id }] }
        : member.role === 'staff'
          ? { $or: [{ audience: 'all_staff' }, { audience: 'all_school' }, { audience: 'school_inbox' }, { senderId: req.user._id }, { recipientId: req.user._id }] }
          : { $or: [{ audience: { $in: ['all_parents','all_staff','all_school','school_inbox'] } }, { senderId: req.user._id }, { recipientId: req.user._id }] };
      const page = pageOptions(req);
      const q = String(req.query.q || '').trim().slice(0, 120);
      const filter = { schoolId: req.params.schoolId, ...visibility };
      // Date filters use the server's local calendar boundaries, with Monday as
      // the start of the week. "all" intentionally leaves the inbox unbounded.
      const period = String(req.query.period || 'all').toLowerCase();
      if (['today', 'week', 'month'].includes(period)) {
        const now = new Date();
        const start = new Date(now);
        start.setHours(0, 0, 0, 0);
        if (period === 'week') {
          const daysSinceMonday = (start.getDay() + 6) % 7;
          start.setDate(start.getDate() - daysSinceMonday);
        } else if (period === 'month') {
          start.setDate(1);
        }
        filter.createdAt = { $gte: start, $lte: now };
      }
      if (member.role === 'admin' && req.query.audience && ['direct','all_parents','all_staff','all_school','school_inbox'].includes(String(req.query.audience))) {
        filter.audience = String(req.query.audience);
      }
      if (q) {
        const safe = q.replace(/[.*+?^${}()|[\]\\]/g, (match) => `\\${match}`);
        const matchingUsers = await User.find({
          $or: [{ name: { $regex: safe, $options: 'i' } }, { email: { $regex: safe, $options: 'i' } }],
        }).select('_id').limit(200).lean();
        filter.$and = [{
          $or: [
            { subject: { $regex: safe, $options: 'i' } },
            { body: { $regex: safe, $options: 'i' } },
            { senderId: { $in: matchingUsers.map(user => user._id) } },
          ],
        }];
      }
      const [rows, total] = await Promise.all([
        SchoolMessage.find(filter).sort({ createdAt: -1 }).skip(page.skip).limit(page.limit).populate('senderId', 'name email').lean(),
        SchoolMessage.countDocuments(filter),
      ]);
      const messages = rows.map(message => ({
        ...message,
        sender: message.senderId && typeof message.senderId === 'object'
          ? { id: String(message.senderId._id), name: message.senderId.name || message.senderId.email || 'School member', email: message.senderId.email || '' }
          : { id: String(message.senderId || ''), name: 'School member', email: '' },
        senderId: message.senderId && typeof message.senderId === 'object' ? String(message.senderId._id) : message.senderId,
      }));
      return res.json({ messages, total, page: page.page, limit: page.limit });
    } catch (error) { return next(error); }
  });

  // School-owned class/grade options; include legacy classes already in student/fee records.
  app.get('/api/schools/:schoolId/classes', auth, requireRole('admin','staff'), async (req, res, next) => {
    try {
      const school = await School.findById(req.params.schoolId).select('classNames').lean();
      if (!school) return res.status(404).json({ error: 'School workspace not found' });
      const [studentClasses, feeClasses] = await Promise.all([
        SchoolStudent.distinct('className', { schoolId: req.params.schoolId, className: { $type: 'string', $ne: '' } }),
        SchoolFeeStructure.distinct('className', { schoolId: req.params.schoolId, className: { $type: 'string', $ne: '' } }),
      ]);
      const classes = [...new Set([...(school.classNames || []), ...studentClasses, ...feeClasses]
        .map(value => String(value || '').trim()).filter(Boolean))]
        .sort((a, b) => a.localeCompare(b, undefined, { numeric: true, sensitivity: 'base' }));
      return res.json({ classes });
    } catch (error) { return next(error); }
  });

  app.post('/api/schools/:schoolId/classes', auth, requireRole('admin'), async (req, res, next) => {
    try {
      const className = String(req.body?.className || '').trim().replace(/\s+/g, ' ');
      if (!className || className.length > 80) return res.status(400).json({ error: 'Enter a class or grade name (1–80 characters).' });
      const school = await School.findById(req.params.schoolId);
      if (!school) return res.status(404).json({ error: 'School workspace not found' });
      const classes = [...new Set((school.classNames || []).map(value => String(value).trim()).filter(Boolean))];
      const existing = classes.find(value => value.toLowerCase() === className.toLowerCase());
      if (!existing) {
        classes.push(className);
        school.classNames = classes;
        await school.save();
      }
      const [studentClasses, feeClasses] = await Promise.all([
        SchoolStudent.distinct('className', { schoolId: req.params.schoolId, className: { $type: 'string', $ne: '' } }),
        SchoolFeeStructure.distinct('className', { schoolId: req.params.schoolId, className: { $type: 'string', $ne: '' } }),
      ]);
      const allClasses = [...new Set([...classes, ...studentClasses, ...feeClasses].map(value => String(value || '').trim()).filter(Boolean))]
        .sort((a, b) => a.localeCompare(b, undefined, { numeric: true, sensitivity: 'base' }));
      return res.status(existing ? 200 : 201).json({ classes: allClasses, className: existing || className });
    } catch (error) { return next(error); }
  });

  app.get('/api/schools/:schoolId/fee-structures', auth, requireRole('admin','staff'), async (req, res, next) => {
    try {
      const filter = { schoolId: req.params.schoolId };
      if (req.query.includeArchived !== 'true') filter.status = 'ACTIVE';
      const page = pageOptions(req);
      const [structures, total] = await Promise.all([
        SchoolFeeStructure.find(filter).sort({ className: 1, academicYear: -1, term: 1, version: -1 }).skip(page.skip).limit(page.limit).lean(),
        SchoolFeeStructure.countDocuments(filter),
      ]);
      return res.json({ structures, total, page: page.page, limit: page.limit });
    } catch (error) { return next(error); }
  });

  app.post('/api/schools/:schoolId/fee-structures', auth, requireRole('admin'), async (req, res, next) => {
    try {
      const input = normalizeFeeStructureInput(req.body);
      if (!input) return res.status(400).json({ error: 'Enter a class, academic year, term, and 1–100 unique positive whole-KSh fee items.' });
      const classExists = await SchoolStudent.exists({ schoolId: req.params.schoolId, className: input.className, active: true });
      if (!classExists) return res.status(400).json({ error: 'Choose a class/grade that exists in this school’s active student register.' });
      const key = { schoolId: req.params.schoolId, className: input.className, academicYear: input.academicYear, term: input.term };
      const previousActive = await SchoolFeeStructure.findOne({ ...key, status: 'ACTIVE' }).lean();
      const latest = await SchoolFeeStructure.findOne(key).sort({ academicYear: -1, version: -1 }).lean();
      const version = Number(latest?.version || 0) + 1;
      if (previousActive) {
        await SchoolFeeStructure.updateOne({ _id: previousActive._id, status: 'ACTIVE' }, { $set: { status: 'ARCHIVED', archivedAt: new Date(), updatedBy: req.user._id } });
      }
      try {
        const structure = await SchoolFeeStructure.create({
          ...key, ...input, version, status: 'ACTIVE',
          createdBy: req.user._id, updatedBy: req.user._id,
        });
        return res.status(201).json({ structure, previousVersionArchived: Boolean(previousActive), note: 'This is a new version. Already-issued student charges are unchanged; issue this version only to students who do not already have a charge for this period.' });
      } catch (error) {
        // Restore the previous active version if a competing update wins the unique version/active transition.
        if (previousActive) {
          const anotherActive = await SchoolFeeStructure.exists({ ...key, status: 'ACTIVE' });
          if (!anotherActive) await SchoolFeeStructure.updateOne({ _id: previousActive._id }, { $set: { status: 'ACTIVE' }, $unset: { archivedAt: 1 } });
        }
        if (error?.code === 11000) return res.status(409).json({ error: 'Another administrator updated this fee structure concurrently. Refresh the list and retry.' });
        throw error;
      }
    } catch (error) { return next(error); }
  });

  // Permanently remove a fee template only while it has no issued student charges.
  // Issued charges and payment history are immutable and must never be deleted with a template.
  app.delete('/api/schools/:schoolId/fee-structures/:structureId', auth, requireRole('admin'), async (req, res, next) => {
    try {
      if (!mongoose.isValidObjectId(req.params.structureId)) return res.status(400).json({ error: 'Invalid fee structure id' });
      const filter = { _id: req.params.structureId, schoolId: req.params.schoolId };
      const structure = await SchoolFeeStructure.findOne(filter).lean();
      if (!structure) return res.status(404).json({ error: 'Fee structure not found in this school' });
      const issuedCharges = await SchoolStudentCharge.countDocuments({
        schoolId: req.params.schoolId, structureId: structure._id,
      });
      if (issuedCharges > 0) return res.status(409).json({
        error: 'This fee structure has already been issued to students and cannot be deleted. Archive it by creating a new version; existing student charges and payment history are preserved.',
        issuedCharges,
      });
      await SchoolFeeStructure.deleteOne(filter);
      return res.json({ success: true, deletedId: String(structure._id) });
    } catch (error) { return next(error); }
  });

  app.post('/api/schools/:schoolId/fee-structures/:structureId/issue', auth, requireRole('admin'), async (req, res, next) => {
    try {
      if (!mongoose.isValidObjectId(req.params.structureId)) return res.status(400).json({ error: 'Invalid fee structure id' });
      const structure = await SchoolFeeStructure.findOne({ _id: req.params.structureId, schoolId: req.params.schoolId, status: 'ACTIVE' }).lean();
      if (!structure) return res.status(404).json({ error: 'Active fee structure not found in this school' });
      const enrolled = await SchoolStudent.find({ schoolId: req.params.schoolId, className: structure.className, active: true })
        .select('_id fullName admissionNumber className').lean();
      if (!enrolled.length) return res.status(409).json({ error: 'There are no active students in this class to receive charges.' });
      const operations = enrolled.map(student => ({
        updateOne: {
          filter: { schoolId: structure.schoolId, studentId: student._id, academicYear: structure.academicYear, term: structure.term },
          update: { $setOnInsert: {
            schoolId: structure.schoolId, studentId: student._id, studentName: student.fullName,
            admissionNumber: student.admissionNumber, className: student.className,
            academicYear: structure.academicYear, term: structure.term,
            items: structure.items, totalAmount: structure.totalAmount, credits: 0,
            structureId: structure._id, structureVersion: structure.version, issuedBy: req.user._id, issuedAt: new Date(),
          } },
          upsert: true,
        },
      }));
      const result = await SchoolStudentCharge.bulkWrite(operations, { ordered: false });
      return res.json({
        studentsInClass: enrolled.length,
        chargesCreated: result.upsertedCount || 0,
        existingChargesPreserved: enrolled.length - (result.upsertedCount || 0),
        note: 'Issuing is idempotent. Existing student charges are not overwritten by a later fee-structure version.',
      });
    } catch (error) { return next(error); }
  });

  app.get('/api/schools/:schoolId/fee-balances', auth, requireRole('admin','staff','parent'), async (req, res, next) => {
    try {
      let visibleStudents;
      if (req.schoolMembership.role === 'staff') {
        const names = await staffVerifiedStudentNames(req);
        visibleStudents = names.length ? await SchoolStudent.find({ schoolId: req.params.schoolId, active: true, $expr: { $in: [{ $toLower: '$fullName' }, names] } }).select('_id').lean() : [];
      } else {
        visibleStudents = await SchoolStudent.find(schoolStudentFilter(req)).select('_id').lean();
      }
      const studentIds = visibleStudents.map(student => student._id);
      if (!studentIds.length) return res.json({ balances: [], total: 0 });
      const chargeFilter = { schoolId: req.params.schoolId, studentId: { $in: studentIds } };
      if (req.query.academicYear) chargeFilter.academicYear = String(req.query.academicYear).trim().slice(0,40);
      if (req.query.term) chargeFilter.term = String(req.query.term).trim().slice(0,80);
      const charges = await SchoolStudentCharge.find(chargeFilter).sort({ className: 1, studentName: 1, academicYear: -1, term: 1 }).lean();
      const chargeIds = charges.map(charge => charge.studentId);
      const payments = chargeIds.length ? await FeePayment.find({ schoolId: req.params.schoolId, studentId: { $in: chargeIds }, status: 'CONFIRMED' }).select('studentId academicYear term amount status').lean() : [];
      const byPeriod = new Map();
      for (const payment of payments) {
        const key = [String(payment.studentId), String(payment.academicYear || ''), String(payment.term || '')].join('|');
        byPeriod.set(key, [...(byPeriod.get(key) || []), payment]);
      }
      const balances = charges.map(charge => {
        const key = [String(charge.studentId), charge.academicYear, charge.term].join('|');
        const calculated = calculateSchoolFeeBalance({ chargeAmount: charge.totalAmount, credits: charge.credits || 0, payments: byPeriod.get(key) || [] });
        return { ...charge, ...calculated, chargeId: String(charge._id) };
      });
      return res.json({ balances, total: balances.length });
    } catch (error) { return next(error); }
  });

  async function schoolVisibleStudents(req, page = pageOptions(req)) {
    return SchoolStudent.find(schoolStudentFilter(req)).sort({ className: 1, fullName: 1 }).skip(page.skip).limit(page.limit).lean();
  }

  // Prospective families can submit an application; only the school's active admin can review it.
  app.post('/api/schools/:schoolId/admissions', auth, async (req, res, next) => {
    try {
      const school = await School.findById(req.params.schoolId).select('_id').lean();
      if (!school) return res.status(404).json({ error: 'School not found.' });
      const studentName = String(req.body?.studentName || '').trim();
      const requestedClass = String(req.body?.requestedClass || '').trim();
      const guardianName = String(req.body?.guardianName || req.user?.name || '').trim();
      const guardianPhone = String(req.body?.guardianPhone || req.user?.phone || '').trim();
      const guardianEmail = String(req.body?.guardianEmail || req.user?.email || '').trim().toLowerCase();
      if (!studentName || studentName.length > 120 || !requestedClass || requestedClass.length > 80 ||
          !guardianName || !guardianPhone || !/^\S+@\S+\.\S+$/.test(guardianEmail)) {
        return res.status(400).json({ error: 'Enter the learner name, requested class and guardian contact details.' });
      }
      const application = await SchoolAdmission.create({
        schoolId: school._id, applicantId: req.user._id, studentName, requestedClass,
        guardianName, guardianPhone, guardianEmail,
        dateOfBirth: req.body?.dateOfBirth ? new Date(req.body.dateOfBirth) : undefined,
        notes: String(req.body?.notes || '').trim().slice(0, 1000),
      });
      return res.status(201).json({ application: { id: String(application._id), status: application.status, studentName, requestedClass } });
    } catch (error) { return next(error); }
  });

  app.get('/api/schools/:schoolId/admissions', auth, requireRole('admin'), async (req, res, next) => {
    try {
      const status = String(req.query.status || '').toUpperCase();
      const filter = { schoolId: req.params.schoolId, ...( ['PENDING','APPROVED','REJECTED'].includes(status) ? { status } : {} ) };
      const page = pageOptions(req);
      const [applications, total] = await Promise.all([
        SchoolAdmission.find(filter).sort({ createdAt: -1 }).skip(page.skip).limit(page.limit).populate('applicantId','name email').lean(),
        SchoolAdmission.countDocuments(filter),
      ]);
      return res.json({ applications: applications.map(a => ({ ...a, id: String(a._id), applicant: a.applicantId ? { name:a.applicantId.name, email:a.applicantId.email } : null, applicantId: undefined })), total, page:page.page, limit:page.limit });
    } catch (error) { return next(error); }
  });

  app.patch('/api/schools/:schoolId/admissions/:admissionId', auth, requireRole('admin'), async (req, res, next) => {
    try {
      const application = await SchoolAdmission.findOne({ _id:req.params.admissionId, schoolId:req.params.schoolId });
      if (!application) return res.status(404).json({ error: 'Admission application not found.' });
      const action = String(req.body?.action || '').toUpperCase();
      const followUpNote = String(req.body?.followUpNote || '').trim().slice(0,500);
      const followUpAt = req.body?.followUpAt ? new Date(req.body.followUpAt) : null;
      if (action === 'FOLLOW_UP') {
        application.followUpNote = followUpNote;
        application.followUpAt = followUpAt;
        await application.save();
        return res.json({ application: { id:String(application._id), status:application.status, followUpNote:application.followUpNote, followUpAt:application.followUpAt } });
      }
      if (!['APPROVE','REJECT'].includes(action) || application.status !== 'PENDING') return res.status(409).json({ error: 'Only pending applications can be approved or rejected.' });
      if (action === 'APPROVE') {
        const admissionNumber = String(req.body?.admissionNumber || '').trim().toUpperCase();
        if (!/^[A-Z0-9/-]{2,40}$/.test(admissionNumber)) return res.status(400).json({ error: 'Enter a valid admission number to approve this learner.' });
        const student = await SchoolStudent.create({
          schoolId: application.schoolId, admissionNumber, fullName: application.studentName,
          className: application.requestedClass, guardianName: application.guardianName,
          guardianPhone: application.guardianPhone, guardianEmail: application.guardianEmail,
        });
        const applicantMembership = await Membership.findOne({ schoolId: application.schoolId, userId: application.applicantId });
        if (!applicantMembership) {
          await Membership.create({ schoolId: application.schoolId, userId: application.applicantId, role:'parent', studentNames:[application.studentName], active:true });
        } else if (applicantMembership.role === 'parent') {
          applicantMembership.studentNames = [...new Set([...(applicantMembership.studentNames || []), application.studentName])];
          applicantMembership.active = true;
          applicantMembership.membershipStatus = 'ACTIVE';
          await applicantMembership.save();
        }
        application.studentId = student._id;
        application.admissionNumber = admissionNumber;
        application.status = 'APPROVED';
      } else application.status = 'REJECTED';
      application.reviewedBy = req.user._id;
      application.reviewedAt = new Date();
      await application.save();
      return res.json({ application: { id:String(application._id), status:application.status, admissionNumber:application.admissionNumber || null, studentId:application.studentId ? String(application.studentId) : null } });
    } catch (error) {
      if (error?.code === 11000) return res.status(409).json({ error: 'That admission number is already used at this school.' });
      return next(error);
    }
  });

  app.get('/api/schools/:schoolId/students', auth, requireRole('admin','staff','parent'), async (req, res, next) => {
    try {
      const page = pageOptions(req), filter = schoolStudentFilter(req);
      const [students, total] = await Promise.all([schoolVisibleStudents(req, page), SchoolStudent.countDocuments(filter)]);
      return res.json({ students, total, page: page.page, limit: page.limit });
    } catch (error) { return next(error); }
  });

  app.post('/api/schools/:schoolId/students', auth, requireRole('admin'), async (req, res, next) => {
    try {
      const admissionNumber = String(req.body?.admissionNumber || '').trim().toUpperCase();
      const fullName = String(req.body?.fullName || '').trim();
      const className = String(req.body?.className || '').trim();
      if (!/^[A-Z0-9/-]{2,40}$/.test(admissionNumber) || !fullName || fullName.length > 120 || !className || className.length > 80)
        return res.status(400).json({ error: 'Enter a valid admission number, student name and class/grade' });
      const student = await SchoolStudent.create({ schoolId: req.params.schoolId, admissionNumber, fullName, className,
        guardianName: String(req.body?.guardianName || '').trim().slice(0,120),
        guardianPhone: String(req.body?.guardianPhone || '').trim().slice(0,30),
        guardianEmail: String(req.body?.guardianEmail || '').trim().toLowerCase().slice(0,180) });
      return res.status(201).json({ student });
    } catch (error) {
      if (error?.code === 11000) return res.status(409).json({ error: 'That admission number already exists in this school' });
      return next(error);
    }
  });

  // Class changes are recorded per learner and guarded by a conditional update,
  // so concurrent retries cannot append the same academic-year promotion twice.
  app.post('/api/schools/:schoolId/students/promote-class', auth, requireRole('admin'), async (req, res, next) => {
    try {
      const fromClass = String(req.body?.fromClass || '').trim();
      const toClass = String(req.body?.toClass || '').trim();
      const academicYear = String(req.body?.academicYear || '').trim();
      if (!fromClass || fromClass.length > 80 || !toClass || toClass.length > 80 ||
          !academicYear || academicYear.length > 40 || fromClass.toLowerCase() === toClass.toLowerCase()) {
        return res.status(400).json({ error: 'Enter distinct valid current/next classes and an academic year' });
      }
      const now = new Date();
      const result = await SchoolStudent.updateMany({
        schoolId: req.params.schoolId,
        active: true,
        className: fromClass,
        promotionHistory: { $not: { $elemMatch: { fromClass, academicYear } } },
      }, {
        $set: { className: toClass },
        $push: { promotionHistory: { fromClass, toClass, academicYear, promotedAt: now, promotedBy: req.user._id } },
      });
      if (!result.modifiedCount) {
        return res.status(409).json({ error: 'No eligible learners found; this class/year may already have been promoted.' });
      }
      return res.json({ promoted: result.modifiedCount, message: `${result.modifiedCount} learner(s) promoted to ${toClass}.` });
    } catch (error) { return next(error); }
  });

  // Transfer is a soft archive. Financial, attendance and assessment history
  // remains linked to the student and the record can be reviewed by an admin.
  app.post('/api/schools/:schoolId/students/:studentId/transfer', auth, requireRole('admin'), async (req, res, next) => {
    try {
      if (!mongoose.isValidObjectId(req.params.studentId)) return res.status(400).json({ error: 'Invalid student record' });
      const student = await SchoolStudent.findOneAndUpdate({
        _id: req.params.studentId, schoolId: req.params.schoolId, active: true,
      }, { $set: { active: false, transferredOutAt: new Date(), transferredOutBy: req.user._id } }, { new: true });
      if (!student) return res.status(404).json({ error: 'Active student not found in this school' });
      return res.json({ transferred: true, archived: true, id: String(student._id) });
    } catch (error) { return next(error); }
  });

  app.patch('/api/schools/:schoolId/students/:studentId', auth, requireRole('admin'), async (req, res, next) => {
    try {
      if (!mongoose.isValidObjectId(req.params.studentId)) return res.status(400).json({ error: 'Invalid student record' });
      const update = {};
      for (const key of ['fullName','className','guardianName','guardianPhone','guardianEmail']) {
        if (req.body?.[key] !== undefined) update[key] = String(req.body[key]).trim();
      }
      if (req.body?.active !== undefined) update.active = req.body.active === true;
      const student = await SchoolStudent.findOneAndUpdate({ _id: req.params.studentId, schoolId: req.params.schoolId }, { $set: update }, { new: true, runValidators: true });
      if (!student) return res.status(404).json({ error: 'Student not found in this school' });
      return res.json({ student });
    } catch (error) { return next(error); }
  });

  app.get('/api/schools/:schoolId/attendance', auth, requireRole('admin','staff','parent'), async (req, res, next) => {
    try {
      const page = pageOptions(req);
      const visibleStudents = await SchoolStudent.find(schoolStudentFilter(req)).select('_id').lean();
      const filter = { schoolId: req.params.schoolId, studentId: { $in: visibleStudents.map(s => s._id) } };
      if (req.query.date) {
        const date = new Date(String(req.query.date) + 'T00:00:00.000Z');
        if (!Number.isFinite(date.getTime())) return res.status(400).json({ error: 'Use attendance date YYYY-MM-DD' });
        filter.date = date;
      }
      const [attendance, total, students] = await Promise.all([
        SchoolAttendance.find(filter).sort({ date: -1, className: 1, studentName: 1 }).skip(page.skip).limit(page.limit).lean(),
        SchoolAttendance.countDocuments(filter),
        schoolVisibleStudents(req, page),
      ]);
      return res.json({ attendance, students, total, page: page.page, limit: page.limit });
    } catch (error) { return next(error); }
  });

  app.post('/api/schools/:schoolId/attendance', auth, requireRole('admin','staff'), async (req, res, next) => {
    try {
      const studentId = String(req.body?.studentId || ''), status = String(req.body?.status || '');
      const dateText = String(req.body?.date || new Date().toISOString().slice(0,10));
      const date = new Date(dateText + 'T00:00:00.000Z');
      if (!mongoose.isValidObjectId(studentId) || !['present','absent','late','excused'].includes(status) || !/^\d{4}-\d{2}-\d{2}$/.test(dateText) || !Number.isFinite(date.getTime()))
        return res.status(400).json({ error: 'Choose a student, valid date and attendance status' });
      const student = await SchoolStudent.findOne({ _id: studentId, schoolId: req.params.schoolId, active: true }).lean();
      if (!student) return res.status(404).json({ error: 'Active student not found in this school' });
      const record = await SchoolAttendance.findOneAndUpdate({ schoolId: req.params.schoolId, studentId, date },
        { $set: { studentName: student.fullName, admissionNumber: student.admissionNumber, className: student.className, status, note: String(req.body?.note || '').trim().slice(0,300), markedBy: req.user._id } },
        { upsert: true, new: true, runValidators: true, setDefaultsOnInsert: true });
      return res.json({ attendance: record });
    } catch (error) { return next(error); }
  });

  app.patch('/api/schools/:schoolId/attendance/:attendanceId', auth, requireRole('admin','staff'), async (req, res, next) => {
    try {
      if (!mongoose.isValidObjectId(req.params.attendanceId)) return res.status(400).json({ error: 'Invalid attendance record' });
      const record = await SchoolAttendance.findOne({ _id: req.params.attendanceId, schoolId: req.params.schoolId });
      if (!record) return res.status(404).json({ error: 'Attendance record not found' });
      if (req.body?.status !== undefined) {
        const status = String(req.body.status);
        if (!['present','absent','late','excused'].includes(status)) return res.status(400).json({ error: 'Choose a valid attendance status.' });
        record.status = status;
      }
      if (req.body?.date !== undefined) {
        const dateText = String(req.body.date), date = new Date(dateText + 'T00:00:00.000Z');
        if (!/^\d{4}-\d{2}-\d{2}$/.test(dateText) || !Number.isFinite(date.getTime())) return res.status(400).json({ error: 'Use attendance date YYYY-MM-DD.' });
        record.date = date;
      }
      if (req.body?.note !== undefined) record.note = String(req.body.note).trim().slice(0,300);
      record.markedBy = req.user._id;
      await record.save();
      return res.json({ attendance: record });
    } catch (error) { return next(error); }
  });

  app.get('/api/schools/:schoolId/academics', auth, requireRole('admin','staff','parent'), async (req, res, next) => {
    try {
      const page = pageOptions(req);
      const visibleStudents = await SchoolStudent.find(schoolStudentFilter(req)).select('_id').lean();
      const filter = { schoolId: req.params.schoolId, studentId: { $in: visibleStudents.map(s => s._id) } };
      const [assessments, total] = await Promise.all([
        SchoolAssessment.find(filter).sort({ term: -1, className: 1, studentName: 1, subject: 1 }).skip(page.skip).limit(page.limit).lean(),
        SchoolAssessment.countDocuments(filter),
      ]);
      return res.json({ assessments, total, page: page.page, limit: page.limit });
    } catch (error) { return next(error); }
  });

  app.post('/api/schools/:schoolId/academics', auth, requireRole('admin','staff'), async (req, res, next) => {
    try {
      const studentId = String(req.body?.studentId || '');
      const learningArea = String(req.body?.learningArea || req.body?.subject || '').trim();
      const assessment = String(req.body?.assessment || '').trim(), term = String(req.body?.term || '').trim();
      const gradingMode = req.body?.gradingMode === 'MARKS' ? 'MARKS' : 'CBC';
      const competencyLevel = String(req.body?.competencyLevel || '').trim().toUpperCase();
      const score = Number(req.body?.score), outOf = Number(req.body?.outOf ?? 100);
      if (!mongoose.isValidObjectId(studentId) || !learningArea || learningArea.length > 80 || !assessment || assessment.length > 120 || !term || term.length > 80)
        return res.status(400).json({ error: 'Choose a student and enter a learning area, assessment and term.' });
      if (gradingMode === 'CBC' && !['EE','ME','AE','BE','NE'].includes(competencyLevel))
        return res.status(400).json({ error: 'Choose a valid CBC competency level: EE, ME, AE, BE or NE.' });
      if (gradingMode === 'MARKS' && (!Number.isFinite(score) || !Number.isFinite(outOf) || outOf <= 0 || score < 0 || score > outOf || outOf > 10000))
        return res.status(400).json({ error: 'Enter valid marks; score cannot exceed total marks.' });
      const student = await SchoolStudent.findOne({ _id: studentId, schoolId: req.params.schoolId, active: true }).lean();
      if (!student) return res.status(404).json({ error: 'Active student not found in this school' });
      const record = await SchoolAssessment.create({
        schoolId: req.params.schoolId, studentId, studentName: student.fullName, admissionNumber: student.admissionNumber,
        className: student.className, subject: learningArea, learningArea, assessment, term, gradingMode,
        strand: String(req.body?.strand || '').trim().slice(0,120), subStrand: String(req.body?.subStrand || '').trim().slice(0,120),
        academicYear: String(req.body?.academicYear || '').trim().slice(0,40),
        competencyLevel: gradingMode === 'CBC' ? competencyLevel : undefined,
        score: gradingMode === 'MARKS' ? score : null, outOf: gradingMode === 'MARKS' ? outOf : null,
        teacherNote: String(req.body?.teacherNote || '').trim().slice(0,500), recordedBy: req.user._id,
      });
      return res.status(201).json({ assessment: record });
    } catch (error) {
      if (error?.code === 11000) return res.status(409).json({ error: 'That assessment has already been recorded for this student and term' });
      return next(error);
    }
  });

  app.patch('/api/schools/:schoolId/academics/:recordId', auth, requireRole('admin','staff'), async (req, res, next) => {
    try {
      if (!mongoose.isValidObjectId(req.params.recordId)) return res.status(400).json({ error: 'Invalid assessment record' });
      const record = await SchoolAssessment.findOne({ _id: req.params.recordId, schoolId: req.params.schoolId });
      if (!record) return res.status(404).json({ error: 'Assessment record not found' });
      const learningArea = req.body?.learningArea ?? req.body?.subject;
      if (learningArea !== undefined) {
        const value = String(learningArea).trim();
        if (!value || value.length > 80) return res.status(400).json({ error: 'Learning area must contain 1–80 characters.' });
        record.subject = value; record.learningArea = value;
      }
      for (const key of ['assessment','term','strand','subStrand','academicYear','teacherNote']) {
        if (req.body?.[key] !== undefined) record[key] = String(req.body[key]).trim().slice(0, key === 'teacherNote' ? 500 : key === 'academicYear' ? 40 : 120);
      }
      if (req.body?.gradingMode !== undefined) {
        if (!['CBC','MARKS'].includes(req.body.gradingMode)) return res.status(400).json({ error: 'Unsupported grading mode.' });
        record.gradingMode = req.body.gradingMode;
      }
      if (record.gradingMode === 'CBC') {
        if (req.body?.competencyLevel !== undefined) record.competencyLevel = String(req.body.competencyLevel).trim().toUpperCase();
        if (!['EE','ME','AE','BE','NE'].includes(record.competencyLevel)) return res.status(400).json({ error: 'Choose a valid CBC competency level.' });
        record.score = null; record.outOf = null;
      } else {
        if (req.body?.score !== undefined) record.score = Number(req.body.score);
        if (req.body?.outOf !== undefined) record.outOf = Number(req.body.outOf);
        if (!Number.isFinite(record.score) || !Number.isFinite(record.outOf) || record.score < 0 || record.outOf <= 0 || record.score > record.outOf)
          return res.status(400).json({ error: 'Enter valid marks; score cannot exceed total marks.' });
        record.competencyLevel = undefined;
      }
      await record.save();
      return res.json({ assessment: record });
    } catch (error) { return next(error); }
  });

  app.delete('/api/schools/:schoolId/academics/:recordId', auth, requireRole('admin','staff'), async (req, res, next) => {
    try {
      const result = await SchoolAssessment.deleteOne({ _id: req.params.recordId, schoolId: req.params.schoolId });
      if (!result.deletedCount) return res.status(404).json({ error: 'Assessment record not found' });
      return res.json({ deleted: true, id: req.params.recordId });
    } catch (error) { return next(error); }
  });
  app.patch('/api/schools/:schoolId/members/:memberId', auth, requireRole('admin'), async (req, res, next) => {
    try {
      const role = String(req.body?.role || '').trim();
      const staffDesignation = String(req.body?.staffDesignation || '').trim();
      const active = req.body?.active;
      if (role && !['staff','parent'].includes(role)) return res.status(400).json({ error:'Only staff and parent roles can be assigned.' });
      if (role === 'staff' && !['Teacher','Class teacher','Subject teacher','Head teacher','Cook','Cleaner','Other staff'].includes(staffDesignation)) return res.status(400).json({ error:'Choose a valid staff designation.' });
      const update = {};
      if (role) { update.role = role; update.staffDesignation = role === 'staff' ? staffDesignation : ''; }
      if (typeof active === 'boolean') { update.active = active; update.membershipStatus = active ? 'ACTIVE' : 'DEACTIVATED'; }
      if (!Object.keys(update).length) return res.status(400).json({ error:'Provide a role or active status change.' });
      const member = await Membership.findOneAndUpdate({ _id:req.params.memberId, schoolId:req.params.schoolId, role:{ $in:['staff','parent'] } }, { $set:update }, { new:true, runValidators:true });
      if (!member) return res.status(404).json({ error:'School member not found.' });
      return res.json({ member:{ id:String(member._id), role:member.role, staffDesignation:member.staffDesignation, active:member.active } });
    } catch(error) { return next(error); }
  });

  app.delete('/api/schools/:schoolId/members/:memberId', auth, requireRole('admin'), async (req, res, next) => {
    try {
      const member = await Membership.findOneAndUpdate({ _id: req.params.memberId, schoolId: req.params.schoolId, active: true }, { $set: { active: false, membershipStatus:'DEACTIVATED' } }, { new: true });
      if (!member) return res.status(404).json({ error: 'Active school member not found' });
      return res.json({ deleted: true, archived: true, id: String(member._id) });
    } catch (error) { return next(error); }
  });

  app.post('/api/schools/:schoolId/fees', auth, requireRole('parent'), async (req, res, next) => {
    try {
      const studentName = String(req.body?.studentName || '').trim();
      const term = String(req.body?.term || '').trim();
      const amount = Number(req.body?.amount);
      const phone = normalizeMpesaPhone(String(req.body?.phone || req.user?.phone || ''));
      if (!studentName || studentName.length > 100 || !(req.schoolMembership.studentNames || []).some(name => String(name).trim().toLowerCase() === studentName.toLowerCase())) return res.status(403).json({ error: 'Choose a student linked to your parent account' });
      // A membership name alone is not proof of enrolment: fees can be requested only for a pupil in this school's active register.
      const matchingStudents = await SchoolStudent.find({
        schoolId: req.params.schoolId, active: true,
        $expr: { $eq: [{ $toLower: '$fullName' }, studentName.toLowerCase()] },
      }).select('_id fullName admissionNumber className').limit(2).lean();
      if (matchingStudents.length===0) return res.status(404).json({ error: 'This student is not in the school register yet. Contact the school office to link the correct registered pupil.' });
      if (matchingStudents.length>1) return res.status(409).json({error:'More than one active student has this name. Ask the school office to resolve the linked student record before paying.'});
      const registeredStudent=matchingStudents[0];
      if (!Number.isSafeInteger(amount) || amount < 1 || amount > 150000 || !term || term.length > 80) return res.status(400).json({ error: 'Enter a valid whole-KSh amount and school term' });
      const requestedAcademicYear = String(req.body?.academicYear || '').trim().slice(0, 40);
      let feeContext = { studentId: registeredStudent._id, className: registeredStudent.className, academicYear: requestedAcademicYear || 'unspecified' };
      const schoolHasFeeStructures = await SchoolFeeStructure.exists({ schoolId: req.params.schoolId, status: 'ACTIVE' });
      if (schoolHasFeeStructures) {
        const structureFilter = {
          schoolId: req.params.schoolId, className: registeredStudent.className, term, status: 'ACTIVE',
          ...(requestedAcademicYear ? { academicYear: requestedAcademicYear } : {}),
        };
        const matchingStructures=await SchoolFeeStructure.find(structureFilter).sort({academicYear:-1,version:-1}).lean();
        const applicableYears=[...new Set(matchingStructures.map(item=>String(item.academicYear||'')))];
        if(!requestedAcademicYear&&applicableYears.length>1)return res.status(409).json({error:'Choose the academic year for this fee payment.',academicYears:applicableYears});
        const structure=matchingStructures[0];
        if (!structure) return res.status(409).json({ error: 'No active fee structure is configured for this student’s class and term. Ask the school administrator to configure it first.' });
        const charge = await SchoolStudentCharge.findOne({
          schoolId: req.params.schoolId, studentId: registeredStudent._id,
          academicYear: structure.academicYear, term,
        }).lean();
        if (!charge) return res.status(409).json({ error: 'Fees have not been issued to this student for the selected period. Ask the school administrator to issue the class fee structure.' });
        const confirmedPayments = await FeePayment.find({
          schoolId: req.params.schoolId, studentId: registeredStudent._id,
          academicYear: structure.academicYear, term, status: 'CONFIRMED',
        }).select('amount status').lean();
        const balance = calculateSchoolFeeBalance({ chargeAmount: charge.totalAmount, credits: charge.credits || 0, payments: confirmedPayments });
        if (balance.balance <= 0) return res.status(409).json({ error: 'There is no outstanding balance for this student and period.' });
        if (amount > balance.balance) return res.status(400).json({ error: 'Payment amount cannot exceed the current outstanding balance.', outstandingBalance: balance.balance });
        feeContext = { studentId: registeredStudent._id, className: registeredStudent.className, academicYear: structure.academicYear, chargeId: charge._id };
      }
      const school = await School.findById(req.params.schoolId).select('+paymentProfile.darajaConsumerKeyEnc +paymentProfile.darajaConsumerSecretEnc +paymentProfile.darajaPasskeyEnc').lean();
      const requestedMethod = String(req.body?.paymentMethod || school?.paymentProfile?.method || '');
      if (!['mpesa_paybill','mpesa_till','mpesa_send_money','bank'].includes(requestedMethod)) return res.status(400).json({ error: 'Choose one of the school’s configured fee payment methods.' });
      if (!school || (!school.paymentProfile?.method && requestedMethod !== 'mpesa_send_money')) return res.status(409).json({ error: 'This school has not configured payment details. Contact the school office before paying.' });
      if (requestedMethod === 'mpesa_send_money') {
        let officialPhone = normalizeMpesaPhone(school.officialPhone || '');
        if (!officialPhone) {
          const verification = await SchoolVerificationRequest.findOne({ schoolId: req.params.schoolId, status: 'APPROVED' }).select('officialPhone').sort({ reviewedAt: -1 }).lean();
          officialPhone = normalizeMpesaPhone(verification?.officialPhone || '');
        }
        if (!officialPhone) return res.status(409).json({ error: 'The school has not configured a verified M-Pesa phone number for Send Money.' });
        const paymentReference = 'SCH-' + randomUUID().replace(/-/g, '').slice(0, 12).toUpperCase();
        const payment = await FeePayment.create({ paymentReference, schoolId: school._id, parentId: req.user._id, studentName, amount, term, ...feeContext, paymentMethod: requestedMethod, destinationNumber: officialPhone, payerPhone: phone, status: 'PENDING_VERIFICATION' });
        return res.status(201).json({ payment: { paymentReference, schoolName: school.name, studentName, amount, term, status: payment.status }, paymentDestination: { method: requestedMethod, officialPhone }, note: 'Send the amount to the school’s configured M-Pesa phone using Send Money. This record remains pending until school staff verify the M-Pesa receipt.' });
      }
      if (requestedMethod !== school.paymentProfile.method) return res.status(409).json({ error: 'The selected Till, Paybill or bank destination is not configured for this school.' });
      const isMpesa = ['mpesa_paybill','mpesa_till'].includes(requestedMethod);
      if (isMpesa && !phone) return res.status(400).json({ error: 'Enter a valid Kenyan M-Pesa phone number to receive the school fee STK prompt.' });
      if (isMpesa && (!school.paymentProfile.darajaConsumerKeyEnc || !school.paymentProfile.darajaConsumerSecretEnc || !school.paymentProfile.darajaPasskeyEnc)) return res.status(409).json({ error: 'This school has configured a Paybill/Till destination but has not completed its own Daraja STK Push setup. Contact the school administrator; no payment prompt has been sent.' });
      if(isMpesa){
        const existingPending=await FeePayment.findOne({schoolId:school._id,status:'PENDING_STK',term,academicYear:feeContext.academicYear,...(feeContext.chargeId?{chargeId:feeContext.chargeId}:{}),$and:[{$or:[{studentId:registeredStudent._id},{studentId:{$exists:false},studentName:registeredStudent.fullName}]}]}).sort({createdAt:-1}).lean();
        if(existingPending && String(existingPending.parentId)!==String(req.user._id))return res.status(409).json({error:'An unresolved school fee prompt already exists for this student and term. Ask the parent who started it or the school office to reconcile it before another payment is initiated.'});
        if(existingPending)return res.status(200).json({payment:{paymentReference:existingPending.paymentReference,schoolName:school.name,studentName:existingPending.studentName,amount:existingPending.amount,term:existingPending.term,status:existingPending.status,checkoutRequestId:existingPending.checkoutRequestId||null},paymentDestination:{method:existingPending.paymentMethod,destinationNumber:existingPending.destinationNumber},note:'An unresolved school fee prompt already exists for this student and term. Do not start another prompt; wait for its callback or ask the school office to reconcile the actual transaction.'});
      }
      const paymentReference = 'SCH-' + randomUUID().replace(/-/g, '').slice(0, 12).toUpperCase();
      const destinationNumber = requestedMethod === 'mpesa_paybill' ? school.paymentProfile.paybillNumber : requestedMethod === 'mpesa_till' ? school.paymentProfile.tillNumber : undefined;
      const payment = await FeePayment.create({ paymentReference, schoolId: school._id, parentId: req.user._id, studentName, amount, term, ...feeContext, paymentMethod: requestedMethod, destinationNumber, payerPhone: phone||undefined, ...(isMpesa ? { status: 'PENDING_STK' } : { status: 'PENDING_VERIFICATION' }) });
      if (isMpesa) {
        try {
          const provider = providerForSchool(school);
          payment.providerName = provider.name;
          payment.providerShortcode = provider.shortcode;
          payment.providerEndpoint = provider.endpointBaseUrl;
          const refs = await provider.initiate({ paymentId: paymentReference, amount, phone, description: 'School fees', now: new Date() });
          payment.checkoutRequestId = refs.checkoutRequestId;
          payment.merchantRequestId = refs.merchantRequestId;
          await payment.save();
          return res.status(201).json({ payment: { paymentReference, schoolName: school.name, studentName, amount, term, status: payment.status, checkoutRequestId: payment.checkoutRequestId }, paymentDestination: { method: requestedMethod, paybillNumber: school.paymentProfile.paybillNumber, tillNumber: school.paymentProfile.tillNumber }, note: 'A school-specific M-Pesa STK Push was submitted to Safaricom. The fee is not confirmed until the Daraja callback verifies the amount, payer phone and receipt number.' });
        } catch (error) {
          const outcomeUnknown=['stk_transport','stk_response'].includes(error?.stage);
          if(outcomeUnknown){
            const at=new Date();
            await FeePayment.updateOne({_id:payment._id,status:'PENDING_STK'},{$set:{initiationUncertainAt:at},$push:{reconciliationHistory:{$each:[{at,outcome:'STK_INITIATION_UNKNOWN',stage:error?.stage||'unknown'}],$slice:-10}}});
          }else await FeePayment.updateOne({ _id: payment._id, status: 'PENDING_STK' }, { $set: { status: 'FAILED', callbackProcessedAt: new Date() } });
          console.error('School STK Push initiation failed', { stage: error?.stage || 'configuration_or_unknown' });
          return res.status(503).json({ error: outcomeUnknown?'Safaricom did not establish the STK outcome. The fee remains pending; do not retry until the school checks Daraja or verifies the actual receipt.':'Safaricom rejected the school fee STK request. No receipt was issued. Check the school Daraja configuration and try again.',paymentReference,status:outcomeUnknown?'PENDING_STK':'FAILED',outcomeUnknown });
        }
      }
      return res.status(201).json({ payment: { paymentReference, schoolName: school.name, studentName, amount, term, status: payment.status }, paymentDestination: { method: requestedMethod, bankName: school.paymentProfile.bankName, accountNumber: school.paymentProfile.accountNumber }, note: 'Bank payment details provided. This record remains pending until school staff verify the bank transaction.' });
    } catch (error) { return next(error); }
  });

  app.post('/api/schools/:schoolId/donations', auth, requireRole('admin','staff','parent'), async (req, res, next) => {
    try {
      const amount = Number(req.body?.amount);
      const phone = normalizeMpesaPhone(String(req.body?.phone || req.user?.phone || ''));
      if (!Number.isSafeInteger(amount) || amount < 1 || amount > 150000) return res.status(400).json({ error: 'Enter a whole-KSh donation amount between 1 and 150,000.' });
      if (!phone) return res.status(400).json({ error: 'Enter a valid Kenyan M-Pesa phone number for the STK prompt.' });
      const school = await School.findById(req.params.schoolId).select('+paymentProfile.darajaConsumerKeyEnc +paymentProfile.darajaConsumerSecretEnc +paymentProfile.darajaPasskeyEnc').lean();
      if (!school) return res.status(404).json({ error: 'School not found.' });
      const profile = school.paymentProfile || {};
      if (!['mpesa_paybill','mpesa_till'].includes(profile.method)) return res.status(409).json({ error: 'Configure an M-Pesa Paybill or Till for this school before accepting STK donations.' });
      if (!profile.darajaConsumerKeyEnc || !profile.darajaConsumerSecretEnc || !profile.darajaPasskeyEnc || !profile.darajaConfiguredAt) return res.status(409).json({ error: 'The school has not completed its Daraja STK Push setup. No payment prompt was sent.' });
      const paymentReference = 'DON-' + randomUUID().replace(/-/g, '').slice(0, 12).toUpperCase();
      const destinationNumber = profile.method === 'mpesa_paybill' ? profile.paybillNumber : profile.tillNumber;
      const existingPending=await SchoolDonation.findOne({schoolId:school._id,donorId:req.user._id,payerPhone:phone,destinationNumber,status:'PENDING_STK'}).sort({createdAt:-1}).lean();
      if(existingPending)return res.status(200).json({donation:{paymentReference:existingPending.paymentReference,schoolName:school.name,amount:existingPending.amount,status:existingPending.status},paymentDestination:{method:existingPending.paymentMethod,destinationNumber},note:'An unresolved donation prompt already exists. Do not start another prompt until the school confirms its outcome.'});
      const donation = await SchoolDonation.create({ paymentReference, schoolId: school._id, donorId: req.user._id, amount, payerPhone: phone, destinationNumber, paymentMethod: profile.method, status: 'PENDING_STK' });
      try {
        const provider = providerForSchool(school);
        donation.providerName = provider.name;
        donation.providerShortcode = provider.shortcode;
        donation.providerEndpoint = provider.endpointBaseUrl;
        const refs = await provider.initiate({ paymentId: paymentReference, amount, phone, description: 'School donation', now: new Date() });
        donation.checkoutRequestId = refs.checkoutRequestId;
        donation.merchantRequestId = refs.merchantRequestId;
        await donation.save();
        return res.status(201).json({ donation: { paymentReference, schoolName: school.name, amount, status: donation.status }, paymentDestination: { method: profile.method, destinationNumber }, note: 'M-Pesa STK Push requested. Check your phone and enter your M-Pesa PIN. The donation is recorded as paid only after Safaricom confirms it.' });
      } catch (error) {
        const outcomeUnknown=['stk_transport','stk_response'].includes(error?.stage);
        if(outcomeUnknown){const at=new Date();await SchoolDonation.updateOne({_id:donation._id,status:'PENDING_STK'},{$set:{initiationUncertainAt:at},$push:{reconciliationHistory:{$each:[{at,outcome:'STK_INITIATION_UNKNOWN',stage:error?.stage||'unknown'}],$slice:-10}}});}
        else await SchoolDonation.updateOne({ _id: donation._id, status: 'PENDING_STK' }, { $set: { status: 'FAILED', callbackProcessedAt: new Date() } });
        console.error('School donation STK initiation failed', { stage: error?.stage || 'configuration_or_unknown' });
        return res.status(503).json({ error: outcomeUnknown?'Safaricom did not establish the donation STK outcome. It remains pending; do not retry until the school checks Daraja.':'Safaricom rejected the donation STK request. Check the school Daraja configuration and try again.',paymentReference,status:outcomeUnknown?'PENDING_STK':'FAILED',outcomeUnknown });
      }
    } catch (error) { return next(error); }
  });

  app.get('/api/schools/:schoolId/fees', auth, requireRole('admin','staff','parent'), async (req, res, next) => {
    try {
      const filter = { schoolId: req.params.schoolId };
      const q = String(req.query.q || '').trim().slice(0,100);
      const statusFilter = String(req.query.status || '').trim().toUpperCase();
      if (['PENDING_STK','PENDING_VERIFICATION','CONFIRMED','FAILED','CANCELLED'].includes(statusFilter)) filter.status = statusFilter;
      if (q) {
        const safe = q.replace(/[.*+?^${}()|[\]\\]/g, (match) => `\\${match}`);
        filter.$or = [{ studentName:{ $regex:safe, $options:'i' } },{ paymentReference:{ $regex:safe, $options:'i' } },{ mpesaReceipt:{ $regex:safe, $options:'i' } }];
      }
      if (req.schoolMembership.role === 'parent') {
        const linkedNames = (req.schoolMembership.studentNames || []).map(name => String(name).trim().toLowerCase()).filter(Boolean);
        filter.$expr = { $in: [{ $toLower: '$studentName' }, linkedNames] };
        filter.parentId = req.user._id;
      } else if (req.schoolMembership.role === 'staff') {
        const names = await staffVerifiedStudentNames(req);
        filter.$expr = { $in: [{ $toLower: '$studentName' }, names] };
      }
      const page = pageOptions(req);
      const [payments, total] = await Promise.all([
        FeePayment.find(filter).select('-receiptHtml -receiptEmailSentTo -receiptEmailLastError -payerPhone +manualVerificationDetails').sort({ createdAt: -1 }).skip(page.skip).limit(page.limit).lean(),
        FeePayment.countDocuments(filter),
      ]);
      // Legacy methods may be inferred from their stored destination or provider
      // checkout references, never from the school's current default configuration.
      const school = await School.findById(req.params.schoolId)
        .select('name code officialPhone paymentProfile.method paymentProfile.paybillNumber paymentProfile.tillNumber paymentProfile.bankName paymentProfile.accountNumber paymentProfile.darajaConfiguredAt +receiptStampDataUrl')
        .lean();
      const profile = school?.paymentProfile || {};
      const resolveRecordMethod = payment => {
        if (schoolPaymentMethodLabel(payment.paymentMethod || payment.method)) {
          return payment.paymentMethod || payment.method;
        }
        const destination = String(payment.destinationNumber || '').trim();
        if (destination && profile.paybillNumber && destination === String(profile.paybillNumber).trim()) return 'mpesa_paybill';
        if (destination && profile.tillNumber && destination === String(profile.tillNumber).trim()) return 'mpesa_till';
        if (destination && (school?.officialPhone || '') === destination) return 'mpesa_send_money';
        // Legacy STK Push payments may have no destination number or saved method.
        // Their Daraja request identifiers are the reliable signal for this channel.
        if (payment.checkoutRequestId || payment.merchantRequestId || payment.status === 'PENDING_STK') return 'mpesa_stk';
        return null;
      };
      // Guardian fields come from the authoritative student register; they are
      // included only after the fee query has already been school/role scoped.
      const paymentStudentNames = [...new Set(payments.map(payment => String(payment.studentName || '').trim().toLowerCase()).filter(Boolean))];
      const guardianRecords = paymentStudentNames.length
        ? await SchoolStudent.find({ schoolId: req.params.schoolId, $expr: { $in: [{ $toLower: '$fullName' }, paymentStudentNames] } }).select('fullName guardianName guardianPhone').lean()
        : [];
      const guardiansByName = new Map(guardianRecords.map(student => [String(student.fullName).trim().toLowerCase(), student]));
      const paymentChargeIds = [...new Set(payments.map(payment => payment.chargeId).filter(Boolean).map(String))];
      const [charges, confirmedChargePayments] = paymentChargeIds.length ? await Promise.all([
        SchoolStudentCharge.find({ _id: { $in: paymentChargeIds }, schoolId: req.params.schoolId }).lean(),
        FeePayment.find({ schoolId: req.params.schoolId, chargeId: { $in: paymentChargeIds }, status: 'CONFIRMED' }).select('chargeId amount status').lean(),
      ]) : [[], []];
      const chargesById = new Map(charges.map(charge => [String(charge._id), charge]));
      const chargePayments = new Map();
      for (const confirmedPayment of confirmedChargePayments) {
        const key = String(confirmedPayment.chargeId);
        chargePayments.set(key, [...(chargePayments.get(key) || []), confirmedPayment]);
      }
      const paymentsWithGuardians = payments.map(payment => {
        const guardian = guardiansByName.get(String(payment.studentName || '').trim().toLowerCase());
        const method = resolveRecordMethod(payment);
        const charge = payment.chargeId ? chargesById.get(String(payment.chargeId)) : null;
        const balance = charge ? calculateSchoolFeeBalance({
          chargeAmount: charge.totalAmount,
          credits: charge.credits || 0,
          payments: chargePayments.get(String(charge._id)) || [],
        }) : null;
        const { checkoutRequestId: _checkoutRequestId, merchantRequestId: _merchantRequestId, manualVerificationDetails: privateManualEvidence, ...publicPayment } = payment;
        const balanceFields = balance ? { totalFeeDue: balance.chargeAmount, outstandingBalance: balance.balance, confirmedPaidForTerm: balance.confirmedPaid, feeBalanceStatus: balance.status } : { totalFeeDue: null, outstandingBalance: null, feeBalanceStatus: 'NOT_CONFIGURED' };
        if (req.schoolMembership.role === 'staff') return {
          _id: payment._id, studentName: payment.studentName, term: payment.term, amount: payment.amount,
          status: payment.status, paymentReference: payment.paymentReference, mpesaReceipt: payment.mpesaReceipt,
          paymentMethod: method, paymentMethodLabel: schoolPaymentMethodLabel(method) || 'Not recorded',
          createdAt: payment.createdAt, verifiedAt: payment.verifiedAt, ...balanceFields,
        };
        return { ...publicPayment, ...(req.schoolMembership.role === 'admin' ? { payerPhone: payment.payerPhone, ...(privateManualEvidence ? { manualVerificationDetails: privateManualEvidence } : {}) } : {}), paymentMethod: method, paymentMethodLabel: schoolPaymentMethodLabel(method) || 'Not recorded',
          guardianName: guardian?.guardianName || '', guardianPhone: guardian?.guardianPhone || '', ...balanceFields };
      });
      let officialPhone = school?.officialPhone || '';
      if (!officialPhone) {
        const verification = await SchoolVerificationRequest.findOne({ schoolId: req.params.schoolId, status: 'APPROVED' })
          .select('officialPhone').sort({ reviewedAt: -1 }).lean();
        officialPhone = verification?.officialPhone || '';
      }
      const paymentOptions = {
        schoolName: school?.name || 'School',
        officialPhone,
        configured: Boolean(profile?.method),
        method: profile?.method || null,
        paybillNumber: profile?.method === 'mpesa_paybill' ? profile.paybillNumber : null,
        tillNumber: profile?.method === 'mpesa_till' ? profile.tillNumber : null,
        bankName: profile?.method === 'bank' ? profile.bankName : null,
        accountNumber: profile?.method === 'bank' ? profile.accountNumber : null,
        darajaConfigured: Boolean(profile?.darajaConfiguredAt),
      };
      return res.json({ payments: paymentsWithGuardians, ...(req.schoolMembership.role === 'staff' ? {} : { paymentOptions }), total, page: page.page, limit: page.limit });
    } catch (error) { return next(error); }
  });

  app.post('/api/schools/:schoolId/fees/:paymentReference/reconcile', auth, requireRole('admin','staff'), async (req, res, next) => {
    try {
      const payment=await FeePayment.findOne({schoolId:req.params.schoolId,paymentReference:req.params.paymentReference,status:'PENDING_STK'});
      if(!payment||!payment.checkoutRequestId||!payment.destinationNumber||!['mpesa_paybill','mpesa_till'].includes(payment.paymentMethod))return res.status(404).json({error:'Pending M-Pesa fee payment not found'});
      const school=await School.findById(req.params.schoolId).select('+paymentProfile.darajaConsumerKeyEnc +paymentProfile.darajaConsumerSecretEnc +paymentProfile.darajaPasskeyEnc').lean();
      if(!school||String(payment.destinationNumber)!==String(school.paymentProfile?.[payment.paymentMethod==='mpesa_paybill'?'paybillNumber':'tillNumber']||''))return res.status(409).json({error:'The payment shortcode no longer matches the school configuration. Use manual reconciliation.'});
      const now=new Date();
      const claimed=await FeePayment.findOneAndUpdate({_id:payment._id,schoolId:req.params.schoolId,status:'PENDING_STK',$and:[{$or:[{reconciliationAttempts:{$lt:5}},{reconciliationAttempts:{$exists:false}}]},{$or:[{nextReconciliationAt:{$exists:false}},{nextReconciliationAt:{$lte:now}}]},{$or:[{reconciliationClaimedAt:{$exists:false}},{reconciliationClaimedAt:{$lt:new Date(now.getTime()-30000)}}]}]},{$inc:{reconciliationAttempts:1},$set:{reconciliationClaimedAt:now}},{new:true});
      if(!claimed)return res.status(409).json({error:payment.reconciliationAttempts>=5?'Automatic status-query limit reached. Verify the actual M-Pesa receipt through the school office.':'A query is already running or the next bounded retry is not yet due.'});
      let result;
      try { result=await providerForSchool(school).queryStatus({checkoutRequestId:claimed.checkoutRequestId}); }
      catch(error) {
        const retryAt=reconciliationRetryAt(claimed.reconciliationAttempts,now);
        await FeePayment.updateOne({_id:claimed._id,schoolId:req.params.schoolId,status:'PENDING_STK',reconciliationClaimedAt:now},{$unset:{reconciliationClaimedAt:1},$set:{nextReconciliationAt:retryAt},$push:{reconciliationHistory:{$each:[{at:now,outcome:'QUERY_UNAVAILABLE',stage:String(error?.stage||'query_error').slice(0,40),nextAttemptAt:retryAt}],$slice:-10}}});
        return res.status(503).json({error:'Daraja status is unavailable. The fee remains pending; retry after the indicated backoff.',retryAt});
      }
      const update={$unset:{reconciliationClaimedAt:1},$set:{nextReconciliationAt:reconciliationRetryAt(claimed.reconciliationAttempts,now)},$push:{reconciliationHistory:{$each:[{at:now,outcome:result.state,resultCode:result.resultCode,description:result.description}],$slice:-10}}};
      if(result.state==='FAILED'||result.state==='CANCELLED')Object.assign(update.$set,{status:result.state,callbackProcessedAt:now,verifiedAt:now});
      const saved=await FeePayment.findOneAndUpdate({_id:claimed._id,schoolId:req.params.schoolId,status:'PENDING_STK',reconciliationClaimedAt:now},update,{new:true});
      if(!saved)return res.status(409).json({error:'The payment changed during reconciliation; refresh its status.'});
      return res.json({payment:{paymentReference:saved.paymentReference,status:saved.status,reconciliationAttempts:saved.reconciliationAttempts},reconciliation:result.state==='SUCCESS_EVIDENCE_INCOMPLETE'?'provider reports success but callback receipt evidence is still required':result.state.toLowerCase()});
    } catch(error) { return next(error); }
  });

  app.post('/api/schools/:schoolId/fees/:paymentReference/verify', auth, requireRole('admin'), async (req, res, next) => {
    try {
      const receipt = String(req.body?.mpesaReceipt || '').trim().toUpperCase();
      if (!/^[A-Z0-9/-]{4,40}$/.test(receipt)) return res.status(400).json({ error: 'Enter the actual payment receipt/reference from the confirmed transaction' });
      const reason = typeof req.body?.reason === 'string' ? req.body.reason.trim() : '';
      const evidenceReference = typeof req.body?.evidenceReference === 'string' ? req.body.evidenceReference.trim() : '';
      const evidenceType = String(req.body?.evidenceType || '');
      const verifiedAmount = Number(req.body?.amount);
      const submittedPhone = normalizeMpesaPhone(req.body?.payerPhone);
      if (reason.length < 20 || reason.length > 500 || !/^[A-Z0-9._/-]{6,120}$/i.test(evidenceReference) || verifiedAmount < 1 || !Number.isSafeInteger(verifiedAmount) || req.body?.currency !== 'KES') return res.status(400).json({ error: 'Provide a 20–500 character reason, evidence reference, matching KSh amount and KES currency' });
      const payment = await FeePayment.findOne({ schoolId: req.params.schoolId, paymentReference: req.params.paymentReference });
      if (!payment) return res.status(404).json({ error: 'Fee record not found' });
      const allowedEvidenceTypes = payment.paymentMethod === 'bank' ? ['bank_statement','provider_support_case'] : ['mpesa_statement','daraja_portal','provider_support_case'];
      if (!allowedEvidenceTypes.includes(evidenceType) || verifiedAmount !== payment.amount || (payment.destinationNumber && String(req.body?.destinationNumber || '').trim() !== String(payment.destinationNumber).trim()) || (payment.payerPhone && submittedPhone !== normalizeMpesaPhone(payment.payerPhone))) return res.status(400).json({ error: 'Evidence must match the recorded payment amount, payer and school destination' });
      if (payment.status === 'CONFIRMED') {
        if (payment.mpesaReceipt === receipt) return res.json({ payment, receiptUrl: '/api/schools/' + req.params.schoolId + '/fees/' + payment.paymentReference + '/receipt' });
        return res.status(409).json({ error: 'This fee record is already confirmed with a different receipt' });
      }
      let confirmed;
      try {
        // Atomic compare-and-set prevents two administrators confirming the same
        // pending record with different receipt numbers at the same time.
        confirmed = await FeePayment.findOneAndUpdate(
          { _id: payment._id, status: { $in: ['PENDING_VERIFICATION','PENDING_STK'] } },
          { $set: { status: 'CONFIRMED', confirmationSource: 'manual_review', mpesaReceipt: receipt, verifiedBy: req.user._id, verifiedAt: new Date(), manualVerificationDetails: { reason, evidenceType, evidenceReference, amount: verifiedAmount, currency: 'KES', payerPhone: submittedPhone, destinationNumber: payment.destinationNumber || null, schoolId: payment.schoolId, paymentReference: payment.paymentReference, reviewerId: req.user._id, reviewedAt: new Date() } } },
          { new: true, runValidators: true }
        );
      } catch (error) { if (error?.code === 11000) return res.status(409).json({ error: 'This M-Pesa receipt has already been used for another fee payment at this school' }); throw error; }
      if (!confirmed) {
        const latest = await FeePayment.findById(payment._id);
        if (latest?.status === 'CONFIRMED' && latest.mpesaReceipt === receipt) return res.json({ payment: latest, receiptUrl: '/api/schools/' + req.params.schoolId + '/fees/' + latest.paymentReference + '/receipt', duplicate: true });
        return res.status(409).json({ error: 'This fee record has already been verified or changed. Refresh the fee list.' });
      }
      const school = await School.findById(req.params.schoolId)
        .select('name code officialPhone paymentProfile.method paymentProfile.paybillNumber paymentProfile.tillNumber +receiptStampDataUrl')
        .lean();
      let resolvedMethod = confirmed.paymentMethod || null;
      if (!schoolPaymentMethodLabel(resolvedMethod)) {
        const destination = String(confirmed.destinationNumber || '').trim();
        if (destination && destination === String(school?.paymentProfile?.paybillNumber || '').trim()) resolvedMethod = 'mpesa_paybill';
        else if (destination && destination === String(school?.paymentProfile?.tillNumber || '').trim()) resolvedMethod = 'mpesa_till';
        else if (destination && destination === String(school?.officialPhone || '').trim()) resolvedMethod = 'mpesa_send_money';
        else resolvedMethod = null;
      }
      if (resolvedMethod && resolvedMethod !== confirmed.paymentMethod) {
        confirmed = await FeePayment.findByIdAndUpdate(
          confirmed._id, { $set: { paymentMethod: resolvedMethod } }, { new: true, runValidators: true },
        );
      }
      let balanceDetails = {};
      if (confirmed.chargeId) {
        const charge = await SchoolStudentCharge.findOne({
          _id: confirmed.chargeId, schoolId: req.params.schoolId,
        }).lean();
        if (charge) {
          const confirmedPayments = await FeePayment.find({
            schoolId: req.params.schoolId, chargeId: charge._id, status: 'CONFIRMED',
          }).select('amount status').lean();
          const calculated = calculateSchoolFeeBalance({
            chargeAmount: charge.totalAmount,
            credits: charge.credits || 0,
            payments: confirmedPayments,
          });
          balanceDetails = { chargeAmount: calculated.chargeAmount, balance: calculated.balance };
        }
      }
      const receiptHtml = renderSchoolReceipt(school, {
        ...confirmed.toObject(), ...balanceDetails,
      });
      await FeePayment.updateOne({ _id: confirmed._id }, { $set: { receiptHtml } });
      await deliverSchoolReceipt(confirmed._id);
      return res.json({ payment: confirmed, receiptUrl: '/api/schools/' + req.params.schoolId + '/fees/' + confirmed.paymentReference + '/receipt' });
    } catch (error) { return next(error); }
  });

  // Safaricom callback: require both request IDs and verify result, amount, payer phone,
  // and receipt before atomically confirming a school fee. Duplicate callbacks are harmless.
  const verifySchoolCallbackStatus = async (payment, outcome) => {
    const school = await School.findById(payment.schoolId)
      .select('+paymentProfile.darajaConsumerKeyEnc +paymentProfile.darajaConsumerSecretEnc +paymentProfile.darajaPasskeyEnc')
      .lean();
    if (!school) return {matches: false, state: 'SCHOOL_NOT_FOUND'};
    const provider = providerForSchool(school);
    if (String(payment.destinationNumber || '') !== String(provider.shortcode || '') ||
        (payment.providerName && payment.providerName !== provider.name) ||
        (payment.providerShortcode && payment.providerShortcode !== provider.shortcode) ||
        (payment.providerEndpoint && payment.providerEndpoint !== provider.endpointBaseUrl)) {
      return {matches: false, state: 'PROVIDER_CONFIGURATION_MISMATCH'};
    }
    const status = await provider.queryStatus({checkoutRequestId: payment.checkoutRequestId});
    return {matches: callbackMatchesDarajaStatus(outcome, status), state: status?.state || 'UNKNOWN'};
  };
  app.post('/api/schools/daraja/callback/:token', schoolDarajaCallbackRateLimit, async (req, res, next) => {
    try {
      if (!isValidDarajaCallbackToken(req.params.token, process.env.SCHOOL_DARAJA_CALLBACK_TOKEN || '')) return res.status(404).json({ error: 'Not found' });
      const cb = req.body?.Body?.stkCallback;
      if (!cb || typeof cb.CheckoutRequestID !== 'string' || typeof cb.MerchantRequestID !== 'string' || !cb.CheckoutRequestID.trim() || !cb.MerchantRequestID.trim() || cb.CheckoutRequestID.length > 100 || cb.MerchantRequestID.length > 100) return res.status(400).json({ error: 'Malformed Daraja callback' });
      // Donations are deliberately stored separately from student fee ledger entries.
      const donation = await SchoolDonation.findOne({ checkoutRequestId: cb.CheckoutRequestID, merchantRequestId: cb.MerchantRequestID });
      if (donation) {
        if (donation.callbackProcessedAt || ['CONFIRMED','FAILED','CANCELLED'].includes(donation.status)) return res.json({ ok: true, duplicate: true });
        const outcome = resolveCallbackOutcome(cb, { amount: donation.amount, totalAmount: donation.amount, phone: donation.payerPhone });
        if (outcome.error) {
          await SchoolDonation.updateOne({ _id: donation._id, status: 'PENDING_STK', callbackProcessedAt: { $exists: false } }, { $push: {reconciliationHistory:{$each:[{at:new Date(),outcome:'CALLBACK_REJECTED',reason:outcome.error}],$slice:-10}} });
          return res.json({ ok: true, rejected: true });
        }
        let providerCheck;
        try { providerCheck = await verifySchoolCallbackStatus(donation, outcome); }
        catch (error) {
          console.warn('School Daraja callback status verification deferred', {stage: String(error?.stage || 'query_error').slice(0, 40), errorType: String(error?.name || 'Error').slice(0, 40)});
          return res.status(503).json({error: 'Provider status is temporarily unavailable; donation remains pending.'});
        }
        if (!providerCheck.matches) return providerCheck.state === 'PENDING'
          ? res.status(503).json({error: 'Provider has not confirmed this callback yet; donation remains pending.'})
          : res.status(409).json({error: 'Provider status conflicts with this callback; donation remains pending for review.'});
        if (outcome.status !== 'SUCCESS') {
          await SchoolDonation.updateOne({ _id: donation._id, status: 'PENDING_STK', callbackProcessedAt: { $exists: false } }, { $set: { status: outcome.status, callbackProcessedAt: new Date() } });
          return res.json({ ok: true });
        }
        const donationItems = Array.isArray(cb.CallbackMetadata?.Item) ? cb.CallbackMetadata.Item : [];
        const donationReceipt = String(donationItems.find(item => item?.Name === 'MpesaReceiptNumber')?.Value || '').trim().toUpperCase();
        if (!/^[A-Z0-9]{6,40}$/.test(donationReceipt)) {
          await SchoolDonation.updateOne({ _id: donation._id, status: 'PENDING_STK', callbackProcessedAt: { $exists: false } }, { $push: {reconciliationHistory:{$each:[{at:new Date(),outcome:'CALLBACK_REJECTED',reason:'missing_or_invalid_receipt'}],$slice:-10}} });
          return res.json({ ok: true, rejected: true });
        }
        try {
          const confirmedDonation = await SchoolDonation.findOneAndUpdate(
            { _id: donation._id, status: 'PENDING_STK', callbackProcessedAt: { $exists: false } },
            { $set: { status: 'CONFIRMED', mpesaReceipt: donationReceipt, callbackProcessedAt: new Date() } },
            { new: true, runValidators: true },
          );
          if (!confirmedDonation) return res.json({ ok: true, duplicate: true });
        } catch (error) {
          if (error?.code === 11000) {
            await SchoolDonation.updateOne({ _id: donation._id, status: 'PENDING_STK', callbackProcessedAt: { $exists: false } }, { $push: {reconciliationHistory:{$each:[{at:new Date(),outcome:'CALLBACK_REJECTED',reason:'receipt_already_used'}],$slice:-10}} });
            return res.json({ ok: true, rejected: true });
          }
          throw error;
        }
        return res.json({ ok: true, donationConfirmed: true });
      }
      const payment = await FeePayment.findOne({ checkoutRequestId: cb.CheckoutRequestID, merchantRequestId: cb.MerchantRequestID });
      if (!payment) return res.json({ ok: true, ignored: true });
      if (payment.status === 'CONFIRMED' && payment.confirmationSource === 'manual_review') {
        const manualCallbackOutcome = resolveCallbackOutcome(cb, { amount: payment.amount, phone: payment.payerPhone });
        if (manualCallbackOutcome.error || manualCallbackOutcome.status !== 'SUCCESS' || manualCallbackOutcome.receipt !== payment.mpesaReceipt) return res.status(409).json({ error: 'Provider callback conflicts with the manually reviewed fee payment; retain both records for investigation' });
        let providerCheck;
        try { providerCheck = await verifySchoolCallbackStatus(payment, manualCallbackOutcome); }
        catch (error) {
          console.warn('School Daraja callback status verification deferred', {stage: String(error?.stage || 'query_error').slice(0, 40), errorType: String(error?.name || 'Error').slice(0, 40)});
          return res.status(503).json({error: 'Provider status is temporarily unavailable; fee payment remains under review.'});
        }
        if (!providerCheck.matches) return res.status(409).json({error: 'Provider status does not confirm the manually reviewed payment; retain it for review.'});
        await FeePayment.updateOne({ _id: payment._id, status: 'CONFIRMED', confirmationSource: 'manual_review', mpesaReceipt: manualCallbackOutcome.receipt }, { $set: { confirmationSource: 'provider_callback' }, $push: { reconciliationHistory: { $each: [{ at: new Date(), outcome: 'LATER_PROVIDER_CALLBACK_MATCHED', receipt: manualCallbackOutcome.receipt }], $slice: -10 } } });
        return res.json({ ok: true, duplicate: true, providerEvidenceMatched: true });
      }
      if (payment.callbackProcessedAt || ['CONFIRMED','FAILED','CANCELLED'].includes(payment.status)) return res.json({ ok: true, duplicate: true });
      const outcome = resolveCallbackOutcome(cb, { amount: payment.amount, totalAmount: payment.amount, phone: payment.payerPhone });
      if (outcome.error) {
        await FeePayment.updateOne({ _id: payment._id, status: 'PENDING_STK', callbackProcessedAt: { $exists: false } }, { $push: {reconciliationHistory:{$each:[{at:new Date(),outcome:'CALLBACK_REJECTED',reason:outcome.error}],$slice:-10}} });
        return res.json({ ok: true, rejected: true });
      }
      let providerCheck;
      try { providerCheck = await verifySchoolCallbackStatus(payment, outcome); }
      catch (error) {
        console.warn('School Daraja callback status verification deferred', {stage: String(error?.stage || 'query_error').slice(0, 40), errorType: String(error?.name || 'Error').slice(0, 40)});
        return res.status(503).json({error: 'Provider status is temporarily unavailable; fee payment remains pending.'});
      }
      if (!providerCheck.matches) return providerCheck.state === 'PENDING'
        ? res.status(503).json({error: 'Provider has not confirmed this callback yet; fee payment remains pending.'})
        : res.status(409).json({error: 'Provider status conflicts with this callback; fee payment remains pending for review.'});
      if (outcome.status !== 'SUCCESS') {
        await FeePayment.updateOne({ _id: payment._id, status: 'PENDING_STK', callbackProcessedAt: { $exists: false } }, { $set: { status: outcome.status, callbackProcessedAt: new Date() } });
        return res.json({ ok: true });
      }
      const items = Array.isArray(cb.CallbackMetadata?.Item) ? cb.CallbackMetadata.Item : [];
      const receipt = String(items.find(item => item?.Name === 'MpesaReceiptNumber')?.Value || '').trim().toUpperCase();
      if (!/^[A-Z0-9]{6,40}$/.test(receipt)) {
        await FeePayment.updateOne({ _id: payment._id, status: 'PENDING_STK', callbackProcessedAt: { $exists: false } }, { $push: {reconciliationHistory:{$each:[{at:new Date(),outcome:'CALLBACK_REJECTED',reason:'missing_or_invalid_receipt'}],$slice:-10}} });
        return res.json({ ok: true, rejected: true });
      }
      const school = await School.findById(payment.schoolId).select('name code paymentProfile.method +receiptStampDataUrl').lean();
      const verifiedAt = new Date();
      const receiptHtml = renderSchoolReceipt(school, { ...payment.toObject(), mpesaReceipt: receipt, verifiedAt });
      let confirmed;
      try {
        confirmed = await FeePayment.findOneAndUpdate(
          { _id: payment._id, status: 'PENDING_STK', callbackProcessedAt: { $exists: false } },
          { $set: { status: 'CONFIRMED', confirmationSource: 'provider_callback', mpesaReceipt: receipt, verifiedAt, callbackProcessedAt: verifiedAt, receiptHtml } },
          { new: true, runValidators: true },
        );
      } catch (error) {
        if (error?.code === 11000) {
          await FeePayment.updateOne({ _id: payment._id, status: 'PENDING_STK', callbackProcessedAt: { $exists: false } }, { $push: {reconciliationHistory:{$each:[{at:new Date(),outcome:'CALLBACK_REJECTED',reason:'receipt_already_used'}],$slice:-10}} });
          return res.json({ ok: true, rejected: true });
        }
        throw error;
      }
      if (!confirmed) return res.json({ ok: true, duplicate: true });
      // Chatify monetizes school workspaces through setup and subscription fees.
      // Do not initiate a percentage-based second STK prompt for school-fee payments.
      res.json({ ok: true });
      deliverSchoolReceipt(confirmed._id).catch(() => console.error('School receipt delivery processing failed'));
      return;
    } catch (error) { return next(error); }
  });

  app.post('/api/schools/:schoolId/fees/:paymentReference/receipt/resend', auth, requireRole('admin'), async (req, res, next) => {
    try {
      const payment = await FeePayment.findOne({ schoolId: req.params.schoolId, paymentReference: req.params.paymentReference });
      if (!payment || payment.status !== 'CONFIRMED') return res.status(409).json({ error: 'Only confirmed payments have receipts that can be delivered' });
      const school = await School.findById(req.params.schoolId).select('name code paymentProfile.method +receiptStampDataUrl').lean();
      const receiptHtml = renderSchoolReceipt(school, payment);
      await FeePayment.updateOne({ _id: payment._id }, { $set: { receiptHtml } });
      const result = await deliverSchoolReceipt(payment._id);
      return res.json({ receiptUrl: '/api/schools/' + req.params.schoolId + '/fees/' + payment.paymentReference + '/receipt', emailDelivery: result });
    } catch (error) { return next(error); }
  });

  app.get('/api/schools/:schoolId/fees/:paymentReference/receipt', auth, requireRole('admin','staff','parent'), async (req, res, next) => {
    try {
      const payment = await FeePayment.findOne({ schoolId: req.params.schoolId, paymentReference: req.params.paymentReference }).select('+receiptHtml').lean();
      if (!payment) return res.status(404).json({ error: 'Fee record not found' });
      if (req.schoolMembership.role === 'parent' && String(payment.parentId) !== String(req.user._id)) return res.status(403).json({ error: 'This receipt belongs to another parent' });
      if (req.schoolMembership.role === 'parent') {
        const linkedNames = (req.schoolMembership.studentNames || []).map(name => String(name).trim().toLowerCase()).filter(Boolean);
        if (String(payment.parentId) !== String(req.user._id) || !linkedNames.includes(String(payment.studentName || '').trim().toLowerCase()))
          return res.status(403).json({ error: 'This receipt is not for a student linked to your parent account.' });
      }
      if (req.schoolMembership.role === 'staff') {
        const verifiedNames = await staffVerifiedStudentNames(req);
        if (!verifiedNames.includes(String(payment.studentName || '').trim().toLowerCase()))
          return res.status(403).json({ error: 'This receipt is not for a verified child linked to your staff account.' });
      }
      if (payment.status !== 'CONFIRMED') return res.status(409).json({ error: 'Receipt unavailable until the school verifies payment' });
      const school = await School.findById(req.params.schoolId)
        .select('name code officialPhone paymentProfile.method paymentProfile.paybillNumber paymentProfile.tillNumber +receiptStampDataUrl')
        .lean();
      let resolvedMethod = payment.paymentMethod || payment.method || null;
      if (!schoolPaymentMethodLabel(resolvedMethod)) {
        const destination = String(payment.destinationNumber || '').trim();
        if (destination && destination === String(school?.paymentProfile?.paybillNumber || '').trim()) resolvedMethod = 'mpesa_paybill';
        else if (destination && destination === String(school?.paymentProfile?.tillNumber || '').trim()) resolvedMethod = 'mpesa_till';
        else if (destination && destination === String(school?.officialPhone || '').trim()) resolvedMethod = 'mpesa_send_money';
        else resolvedMethod = null;
      }
      let balanceDetails = {};
      if (payment.chargeId) {
        const charge = await SchoolStudentCharge.findOne({ _id: payment.chargeId, schoolId: req.params.schoolId }).lean();
        if (charge) {
          const confirmedPayments = await FeePayment.find({
            schoolId: req.params.schoolId, chargeId: charge._id, status: 'CONFIRMED',
          }).select('amount status').lean();
          const calculated = calculateSchoolFeeBalance({
            chargeAmount: charge.totalAmount,
            credits: charge.credits || 0,
            payments: confirmedPayments,
          });
          balanceDetails = { chargeAmount: calculated.chargeAmount, balance: calculated.balance };
        }
      }
      const receiptPayment = { ...payment, paymentMethod: resolvedMethod, ...balanceDetails };
      const receipt = renderSchoolReceipt(school, receiptPayment);
      // Refresh stale cached receipt HTML so historical records also receive the
      // resolved method and current balance when their receipt is downloaded.
      await FeePayment.updateOne({ _id: payment._id }, {
        $set: { paymentMethod: resolvedMethod, receiptHtml: receipt },
      });
      res.setHeader('Content-Type', 'text/html; charset=utf-8');
      res.setHeader('Content-Disposition', 'attachment; filename="school-fee-receipt-' + payment.paymentReference + '.html"');
      return res.send(receipt);

    } catch (error) { return next(error); }
  });
}
