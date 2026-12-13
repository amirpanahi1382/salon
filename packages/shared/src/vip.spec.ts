import {
  deriveVipOutreachExecutionState,
  isVipAllowedRequestCount,
  isVipRegionCode,
  parseVipConfirmedOffer,
  renderVipMessageTemplate,
  VIP_ACTIVE_DRAFT_STATUS,
  VIP_BALE_NOT_AVAILABLE_MESSAGE,
  VIP_IN_PROGRESS_STATUSES,
  VIP_OUTREACH_EXECUTION_STATES,
  nearestVipPackageGroup,
  VIP_QUOTA_EXCEEDED_MESSAGE,
  VIP_QUOTA_MAX,
  VIP_LIST_ROUND_SLOT_CAPACITY,
  VIP_QUOTA_WINDOW_DAYS,
  VIP_REGION_CATALOG,
  VIP_REGION_CODES,
  VIP_REGIONS,
  VIP_RESERVATION_EXPIRED_MESSAGE,
  vipOutreachRequestDisplayTitle,
  vipRecipientAdminCapabilities,
  vipRegionName,
} from './vip';

describe('VIP shared rules', () => {
  it('accepts only 100 for new requests while retaining legacy browse groups', () => {
    expect(isVipAllowedRequestCount(30)).toBe(false);
    expect(isVipAllowedRequestCount(50)).toBe(false);
    expect(isVipAllowedRequestCount(100)).toBe(true);
    expect(isVipAllowedRequestCount(101)).toBe(false);
    expect(isVipAllowedRequestCount(0)).toBe(false);
  });

  it('assigns the nearest package group and breaks ties upward', () => {
    expect(nearestVipPackageGroup(0)).toBeNull();
    expect(nearestVipPackageGroup(28)).toBe(30);
    expect(nearestVipPackageGroup(30)).toBe(30);
    expect(nearestVipPackageGroup(40)).toBe(50);
    expect(nearestVipPackageGroup(52)).toBe(50);
    expect(nearestVipPackageGroup(75)).toBe(100);
    expect(nearestVipPackageGroup(92)).toBe(100);
    expect(nearestVipPackageGroup(100)).toBe(100);
  });

  it('keeps the rolling seven-day quota and one-draft rule as shared policy', () => {
    expect(VIP_QUOTA_MAX).toBe(500);
    expect(VIP_LIST_ROUND_SLOT_CAPACITY).toBe(3);
    expect(VIP_QUOTA_WINDOW_DAYS).toBe(7);
    expect(VIP_IN_PROGRESS_STATUSES).toEqual([
      'SUBMITTED',
      'MANUAL_QUEUED',
      'BALE_NOT_IMPLEMENTED',
    ]);
    expect(VIP_ACTIVE_DRAFT_STATUS).toBe('AWAITING_SAMPLE_WORK');
  });

  it('renders a deterministic Persian template', () => {
    expect(renderVipMessageTemplate('مریم', 'ونک')).toBe(
      'مریم عزیز، نمونه کارها خدمتتون ارسال شده. ما در محدوده ونک تا حالا سعادت حضور شما را نداشتیم و برای رزرو با من تماس بگیرید.',
    );
    expect(renderVipMessageTemplate('مریم', 'ونک', null)).toBe(
      renderVipMessageTemplate('مریم', 'ونک'),
    );
    expect(renderVipMessageTemplate('مریم', 'ونک', { kind: 'PERCENT', amount: '20' })).toBe(
      'مریم عزیز، نمونه کارها خدمتتون ارسال شده. این پیام با ۲۰٪ تخفیف است. ما در محدوده ونک تا حالا سعادت حضور شما را نداشتیم و برای رزرو با من تماس بگیرید.',
    );
    expect(renderVipMessageTemplate('مریم', 'ونک', { kind: 'RIAL', amount: '50000.00' })).toBe(
      'مریم عزیز، نمونه کارها خدمتتون ارسال شده. این پیام با ۵۰۰۰۰.۰۰ ریال تخفیف است. ما در محدوده ونک تا حالا سعادت حضور شما را نداشتیم و برای رزرو با من تماس بگیرید.',
    );
  });

  it('parses percent and rial offers and treats omitted fields as no discount', () => {
    expect(parseVipConfirmedOffer(undefined, undefined)).toBeNull();
    expect(parseVipConfirmedOffer('PERCENT', '20')).toEqual({ kind: 'PERCENT', amount: '20' });
    expect(parseVipConfirmedOffer('RIAL', '50000')).toEqual({ kind: 'RIAL', amount: '50000.00' });
    expect(() => parseVipConfirmedOffer('PERCENT', '0')).toThrow(/1 to 100/);
    expect(() => parseVipConfirmedOffer('RIAL', '0.00')).toThrow(/positive/);
  });

  it('omits the vocative when the VIP target has no name', () => {
    expect(renderVipMessageTemplate(null, 'ونک')).toBe(
      'نمونه کارها خدمتتون ارسال شده. ما در محدوده ونک تا حالا سعادت حضور شما را نداشتیم و برای رزرو با من تماس بگیرید.',
    );
    expect(renderVipMessageTemplate('  ', 'ونک')).toBe(
      'نمونه کارها خدمتتون ارسال شده. ما در محدوده ونک تا حالا سعادت حضور شما را نداشتیم و برای رزرو با من تماس بگیرید.',
    );
  });

  it('exposes stable VIP Bale and reservation error contracts', () => {
    expect(VIP_BALE_NOT_AVAILABLE_MESSAGE).toBe('Bale is not available for VIP outreach');
    expect(VIP_RESERVATION_EXPIRED_MESSAGE).toBe('This VIP request reservation has expired');
  });

  it('exposes the canonical 14-region catalog in code order', () => {
    expect(VIP_REGION_CODES).toEqual([
      '01',
      '02',
      '03',
      '04',
      '05',
      '06',
      '07',
      '08',
      '09',
      '10',
      '11',
      '12',
      '13',
      '14',
    ]);
    expect(VIP_REGIONS).toHaveLength(14);
    expect(VIP_REGIONS.map((row) => row.code)).toEqual([...VIP_REGION_CODES]);
    expect(isVipRegionCode('01')).toBe(true);
    expect(isVipRegionCode('15')).toBe(false);
    expect(isVipRegionCode('1')).toBe(false);
    expect(vipRegionName('01')).toBe(VIP_REGION_CATALOG['01']);
    expect(VIP_REGION_CATALOG['11']).toBe('حومه جنوب؛ حسن‌آباد فشافویه و شمس‌آباد');
    expect(VIP_REGION_CATALOG['14']).toBe('حومه شمال؛ لواسان، فشم و میگون');
  });

  it('derives admin VIP execution from MessageRequest/Delivery, not from request existence', () => {
    expect(VIP_QUOTA_MAX).toBe(500);
    expect(VIP_QUOTA_WINDOW_DAYS).toBe(7);
    expect(VIP_QUOTA_EXCEEDED_MESSAGE).toBe('VIP rolling-window quota would be exceeded');
    expect(VIP_OUTREACH_EXECUTION_STATES).toEqual([
      'NOT_YET_QUEUED',
      'QUEUED',
      'IN_PIPELINE',
      'SENT',
      'FAILED',
      'CANCELLED',
    ]);
    expect(
      deriveVipOutreachExecutionState({
        messageRequestStatus: null,
        deliveryStatus: null,
        submittedAt: null,
      }),
    ).toBe('NOT_YET_QUEUED');
    expect(
      deriveVipOutreachExecutionState({
        messageRequestStatus: 'QUEUED',
        deliveryStatus: null,
        submittedAt: null,
      }),
    ).toBe('QUEUED');
    expect(
      deriveVipOutreachExecutionState({
        messageRequestStatus: 'DISPATCHED',
        deliveryStatus: 'PENDING',
        submittedAt: null,
      }),
    ).toBe('IN_PIPELINE');
    expect(
      deriveVipOutreachExecutionState({
        messageRequestStatus: 'SENT',
        deliveryStatus: 'SENT',
        submittedAt: '2026-09-22T10:00:00.000Z',
      }),
    ).toBe('SENT');
    expect(
      deriveVipOutreachExecutionState({
        messageRequestStatus: 'SENT',
        deliveryStatus: 'SENT',
        submittedAt: null,
      }),
    ).toBe('QUEUED');
    expect(
      deriveVipOutreachExecutionState({
        messageRequestStatus: 'FAILED',
        deliveryStatus: 'FAILED',
        submittedAt: null,
      }),
    ).toBe('FAILED');
    expect(
      deriveVipOutreachExecutionState({
        messageRequestStatus: 'CANCELLED',
        deliveryStatus: 'PENDING',
        submittedAt: null,
      }),
    ).toBe('CANCELLED');
    expect(
      vipRecipientAdminCapabilities({
        messageRequestStatus: 'QUEUED',
        deliveryStatus: null,
        deliveryMode: null,
        submittedAt: null,
      }).canMarkManualSent,
    ).toBe(true);
    expect(
      vipRecipientAdminCapabilities({
        messageRequestStatus: null,
        deliveryStatus: null,
        deliveryMode: null,
        submittedAt: null,
      }).canMarkManualSent,
    ).toBe(false);
  });

  it('derives a stable VIP request display title without using the UUID', () => {
    expect(
      vipOutreachRequestDisplayTitle({
        salonName: 'سالن زیبایی گل',
        regionCode: '03',
        recipientCount: 100,
        requestOrdinal: 2,
      }),
    ).toBe('سالن زیبایی گل — شمال‌غرب؛ سعادت‌آباد، پونک و جنت‌آباد — 100 مخاطب');
    expect(
      vipOutreachRequestDisplayTitle({
        salonName: 'سالن زیبایی گل',
        regionCode: null,
        recipientCount: 30,
        requestOrdinal: 3,
      }),
    ).toBe('سالن زیبایی گل — درخواست VIP شماره 3 — 30 مخاطب');
    for (const code of VIP_REGION_CODES) {
      expect(
        vipOutreachRequestDisplayTitle({
          salonName: 'سالن',
          regionCode: code,
          recipientCount: 30,
          requestOrdinal: 1,
        }),
      ).toBe(`سالن — ${VIP_REGION_CATALOG[code]} — 30 مخاطب`);
    }
    expect(
      vipOutreachRequestDisplayTitle({
        salonName: 'سالن',
        regionCode: '99',
        recipientCount: 30,
        requestOrdinal: 4,
      }),
    ).toBe('سالن — درخواست VIP شماره 4 — 30 مخاطب');
  });
});
