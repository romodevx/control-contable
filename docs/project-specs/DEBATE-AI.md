# DEBATE — Epic AI (AI-assisted capture)

Date: 2026-12-11. Facilitator: scrum-master. Plan: PLAN-ai-assisted-capture.md.

## Agreements
- The Anthropic key lives only on the server; mobile calls our API.
- CFDI XML import is deterministic, with no AI and no quota.
- The user always confirms. The AI pre-fills and never saves.
- Haiku 5.5 by default, with one escalation to Sonnet 5.5 on a failed validation.
- No document bytes or extracted values are stored or logged.
- The flag `module_aiassist` is OFF by default; failures never block the manual form.

## Disagreements and resolution
1. On-device OCR (ML Kit) vs. sending the image.
   - Architect: on-device OCR is better for privacy.
   - Tech lead: layout drives the totals, and OCR of MX invoices is weak.
   - Resolution: send a downscaled image with EXIF stripped; on-device OCR becomes a future
     privacy option.
2. AI decides deductibility vs. rules decide.
   - PM: full AI answers.
   - Security and CPA rule: no.
   - Resolution: rules engine over the CPA-reviewed catalog. The AI only maps free text to a
     catalog key and explains, and its output is limited to the catalog enum.
3. Quota on failed calls.
   - PM: count every call, to cap cost.
   - Product owner: count only successful calls, so users aren't punished for our errors.
   - Resolution: only `outcome=ok` counts; the per-minute rate limit caps abuse.

## Decisions needed from the owner
See PLAN §6: packages, Anthropic account and ZDR, quotas, models, order with CSF, privacy
clause.
