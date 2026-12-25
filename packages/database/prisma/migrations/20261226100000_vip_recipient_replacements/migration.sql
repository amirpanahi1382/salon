SET lock_timeout = '5s';
ALTER TABLE vip_request_recipients ADD COLUMN replaced_by_recipient_id UUID;
CREATE UNIQUE INDEX vip_recipient_request_salon_identity_key ON vip_request_recipients(id,vip_request_id,salon_id);
CREATE UNIQUE INDEX vip_request_recipients_replaced_by_recipient_id_key ON vip_request_recipients(replaced_by_recipient_id);
ALTER TABLE vip_request_recipients ADD CONSTRAINT vip_recipient_replacement_identity_fkey FOREIGN KEY(replaced_by_recipient_id,vip_request_id,salon_id) REFERENCES vip_request_recipients(id,vip_request_id,salon_id) ON DELETE RESTRICT ON UPDATE RESTRICT;
ALTER TABLE vip_request_recipients ADD CONSTRAINT vip_recipient_no_self_replacement CHECK (id <> replaced_by_recipient_id);
CREATE VIEW vip_current_request_recipients WITH (security_invoker = true) AS
SELECT * FROM vip_request_recipients WHERE replaced_by_recipient_id IS NULL;
