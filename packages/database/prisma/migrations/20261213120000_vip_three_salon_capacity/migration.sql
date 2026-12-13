SET LOCAL lock_timeout = '5s';
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM vip_list_round_slots WHERE slot_no > 3) THEN
    RAISE EXCEPTION 'vip_three_salon_capacity_requires_slot_review';
  END IF;
END $$;
ALTER TABLE vip_list_round_slots DROP CONSTRAINT vip_list_round_slots_slot_no_range;
ALTER TABLE vip_list_round_slots ADD CONSTRAINT vip_list_round_slots_slot_no_range CHECK (slot_no BETWEEN 1 AND 3);
