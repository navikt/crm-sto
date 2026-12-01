# Thread representation security overview

Date: 2026-12-01

## Executive summary

The new thread-view endpoint has server-side account and parental authorization;
changing a URL or invoking that endpoint directly was not found to bypass it.
The project owner's clarification is that external record sharing grants access
only to threads for the user's own account; parental representation does not
grant persistent shares to a child's threads. Under that model, the earlier
retained-parent-share scenario is not applicable and is withdrawn as a finding.

The LOW thread-existence error finding has been fixed locally. Both new methods
now return the same handled denial for the reviewed missing/unauthorized and
handled authorization-service failure cases. The fix passed a deployment dry
run with 101 Apex tests; it has not been persistently deployed to an org.

No arbitrary person/user lookup or arbitrary message retrieval without an
effective authorization/share was established. These conclusions are based on
source and inspected scratch-org metadata, not exploitation against live data.

## Findings summary (including resolved findings)

| # | Severity | File | Lines | Vulnerability | Confidence |
|---|----------|------|-------|---------------|------------|
| 1 | ⚪ LOW | [stoThreadView.cls](force-app/main/default/classes/stoThreadView.cls) | 42-60 | Thread-existence error distinction - fixed locally | 10/10 |

## Scope and limitations

This is a source-based review of the thread-representation feature and its
directly related Aura-enabled entry points, not a penetration test or a complete
Salesforce organization audit. The threat model includes authenticated
Experience users directly invoking Apex methods with modified inputs instead of
using the UI, including attempts to select another person's account or thread.

No real customer records were accessed and no live attack requests were made.
The original review was read-only; the subsequent targeted remediation changed
application code and regression tests as described below, but not permissions.
Passing functional tests does not establish that the full authorization design is secure.
Guest-profile permissions, all permission-set assignments, organization-wide
sharing configuration, and production service responses were not independently
audited. The own-account-only external sharing rule above is a project-owner
clarification used in this assessment, not a result of a production audit.

Reviewed local controllers include
[stoThreadView](force-app/main/default/classes/stoThreadView.cls),
[stoPersonContext](force-app/main/default/classes/stoPersonContext.cls),
[stoInboxHelper](force-app/main/default/classes/stoInboxHelper.cls),
[stoHelperClass](force-app/main/default/classes/stoHelperClass.cls), and
[stoReplyContext](force-app/main/default/classes/stoReplyContext.cls), together
with their relevant service, policy, trigger, permission and test dependencies.
Installed message-helper and parental-controller/service source was inspected
through read-only Salesforce Tooling API queries.

## Sharing model and existing message endpoints

The inspected installed `CRM_MessageHelperExperience` class, API version 61,
uses `with sharing`. The following independently callable methods rely on
record sharing rather than invoking the parental-responsibility controller:

- `getMessagesFromThread(threadId)`, lines 6-36: queries message content and
  sender-related fields using the supplied thread ID.
- `getGroupedMessagesFromThread(threadId)`, lines 82-101: independently queries
  message content using the supplied thread ID, excluding JOURNAL events.
- `markAsRead(threadId)`, lines 43-59: updates visible unread messages without a
  current parental check.

The class source was inspected at Tooling API resource
`/services/data/v68.0/tooling/sobjects/ApexClass/01pJX00000Y3QolYAF`.
It is an installed dependency, not a local editable source file.

The local
[STO_Experience permission set](force-app/main/default/permissionsets/STO_Experience.permissionset-meta.xml),
lines 11-14, grants this class. In the inspected scratch org, `Thread__c` sharing
is Private and `Message__c` is ControlledByParent, including external sharing.
Under the clarified sharing model, these routes provide self-access, not an
alternative way for a parent to read a child's thread. Supplying a child's or
unrelated person's thread ID does not itself grant the record visibility needed
to return its messages.

Other sharing-based routes use the same self-access boundary:

- [stoHelperClass.getThread](force-app/main/default/classes/stoHelperClass.cls),
  lines 143-175: thread metadata.
- [stoReplyContext.getReplyContext](force-app/main/default/classes/stoReplyContext.cls),
  lines 19-26: sender/represented names and labels.
- [stoReplyContext.getReplyRecipientFirstName](force-app/main/default/classes/stoReplyContext.cls),
  lines 51-68: recipient first name, additionally subject to Contact visibility.

Original-sender trigger checks additionally restrict replies and closure. They
are separate from read authorization; no unrestricted write bypass was
demonstrated.

No dependency change or removal of legitimate class access is recommended
solely because these self-access methods do not perform parental verification.
Preserve the own-account-only sharing invariant. If a future feature introduces
cross-account or persistent parent shares, reassess these endpoints before
making that change.

Synthetic tests that manually create cross-account shares are useful defense in
depth, but do not establish that the application's sharing rules create them.
Regression coverage should verify that actual external sharing grants only
own-account thread visibility and that unrelated/child IDs cannot retrieve
messages through these self-access routes.

## Finding 1: thread-existence oracle

Original severity: LOW. Confidence: 10/10 from source.
Status: fixed locally and validated; not persistently deployed.

Affected methods:

- `stoThreadView.getThreadView(recordId)`
- `stoThreadView.markAsRead(recordId)`

Relevant code:

- [Thread authorization and owner lookup](force-app/main/default/classes/stoThreadView.cls)
- [Account authorization](force-app/main/default/classes/stoPersonContext.cls)

Before remediation, the controller resolved the thread's account without
sharing. A missing thread produced `Thread not found or unavailable.` An existing
account-backed thread belonging to an unrelated person normally reached account
authorization and produced
`Du har ikke tilgang til samtalene for denne personen.`

An authenticated caller with Apex class access could compare these errors for
candidate thread IDs. This could disclose that a candidate ID identified an
existing account-backed thread even though its content could not be read.

This is not evidence that arbitrary message content, the owner's identity, or
arbitrary person/user existence can be retrieved. Practical enumeration depends
on obtaining candidate IDs and on access limits. Do not treat ID format or
apparent unpredictability as authorization; an ID acquired elsewhere must not
become an unauthorized membership probe.

### Original cause for concern

Yes, as a limited privacy disclosure. Knowing that a particular thread exists
can itself be sensitive when an attacker already has contextual information
about the ID. The finding alone does not establish whose thread it is.

### Remediation

The shared authorization boundary now converts `AuraHandledException`,
`NoParentalResponsibilityException` and `ChildAccountNotFoundException` from
account authorization into the same `AuraHandledException` and message:

`Thread not found or unavailable.`

Missing/accountless threads already use that error. Handled listing/verification
service failures are also masked at this boundary, so an outage does not
reintroduce the reviewed error distinction. Existing service/data-integrity
logging remains at the error origin; no raw identifiers, service payloads or
additional error details are exposed to the caller.

The typed catches cover only the account resolver call. They do not turn
failures into empty successful responses or mask downstream read/write errors.
Parental verification, self/internal access, input validation, sharing context
and elevated query/DML modes are unchanged. Other account-resolver callers keep
their existing error behavior.

### Regression coverage

For both methods, tests assert the same handled exception type and message for:

1. A syntactically valid but nonexistent thread ID.
2. An existing unrelated person's thread.
3. A thread for a formerly authorized child.
4. An accountless thread.
5. Child-list service failure or an invalid child-list response.
6. Verification-service failure.

Tests also require denied operations to fail without returning content or
changing message read state. Successful represented/self access, repeated
verification and ordinary sharing restrictions remain covered. The synthetic
cross-account-share denial test remains defense in depth, not evidence that the
application creates such shares.

The fix addresses the reviewed handled-error distinction. Transport-level
response equivalence and timing resistance were not independently tested;
different database/service work can still produce different latencies.

## Other concerns: findings and remaining assurance

| Concern | Finding | Cause for concern / next action |
|---------|---------|--------------------------------|
| Directly calling the new viewer endpoint to read another person's messages | No arbitrary-content bypass established. Authorization uses the thread's actual account and the authenticated actor, not a caller-supplied parent identity. | No content-access finding under the clarified sharing model. Preserve server-side checks for represented access and own-account sharing for self-access. |
| Learning whether another person has threads or how many | Guarded represented-inbox/open-thread routes authorize the selected account before returning cards, previews or counts. | No arbitrary-account count oracle established on these guarded routes. Existing sharing-based routes remain restricted to own-account records under the clarified model. |
| Testing whether a candidate thread ID exists | The reviewed handled-error distinction is fixed locally. | Finding 1 has regression coverage for both methods. This is not a claim of timing resistance or a complete transport-level non-disclosure audit. |
| Testing whether an arbitrary person/account exists | Identifier-based represented operations call `kanRepresentere` before resolving the local child account. Account-based selection is constrained to the authenticated actor's authorized children. | No arbitrary-person existence oracle established. A post-approval child-account/eligibility failure is not proof of unrestricted enumeration. Normalize unnecessary resolution detail and test false-verification cases. |
| Testing whether an arbitrary user exists | No inspected feature endpoint accepts an arbitrary User ID for lookup. User queries bind to `UserInfo.getUserId()`. | No arbitrary-user lookup established. Sender IDs/names in authorized own-account messages are not evidence of arbitrary-user enumeration. |
| Guessing a different parent identity | The parent/account/contact identity is resolved on the server from the current user. | No caller-controlled parent identity was found. Keep that invariant in future ConversationNote work. |
| Guest, inactive or non-person portal actors | New represented routes require an active Person Account with the matching Person Contact. Guest is excluded from the internal-user parental bypass and ordinarily fails person binding. | Actual guest class/profile access is unverified. Legacy routes do not uniformly use this person check; audit deployed access and test explicit guest/non-person fixtures. |
| Internal users | Nonportal, nonguest actors intentionally use ordinary sharing-context access without parental verification. | This is an intentional separate trust boundary, not a promise of parental checks for staff. Verify role/profile/sharing configuration and intended internal policy. |
| Revoked responsibility, adult/confidential children | Account-based represented access checks eligible-child membership and fresh `kanRepresentere` approval. Eligibility requires Person Contact, `UGRADERT`, parseable nonfuture birth date, and age under 18; ambiguous matching accounts fail. | Guarded represented paths fail closed. Under the clarified model, a former parent has no persistent child-thread share to use through self-access endpoints. |
| Child-option caching | The option-list endpoint is cacheable; child identifiers are also cached per authenticated user within a transaction. Represented reads/submissions still perform verification. | A previously rendered option is not authority. Preserve the fresh server check and test stale selections. |
| Changing thread ownership during a request | New thread/message reads repeat the authorized account predicate; reply context checks its account against the authorized account. | No owner-substitution bypass established. Concurrency behavior was not attacked or exhaustively tested. |
| API 67 and elevated database operations | New thread queries explicitly use `WITH SYSTEM_MODE`; read-state DML uses `update as system`. Record access follows the explicit with/inherited/without-sharing class boundary. | Elevation is deliberate, not proof of access by itself. Maintain account/relationship gates before represented reads and add regression tests when changing modes or API versions. |
| Extra sensitive fields sent to the browser | Authorized payloads contain message text, sender-related IDs/names and message flags. Child options include a person identifier and age/name label. | This is authorized data delivery, not a demonstrated unauthorized disclosure. Review data minimization, client logging and whether every field is necessary. |
| Read-state changes | New mark-read checks authorization and account binding before updating unread messages; it is separate from retrieval. It updates matching unread messages, not just displayed non-JOURNAL messages. | Intended state change; verify policy for represented read markers. Existing message mark-read is sharing-bound self-access under the clarified model. |
| Service outages and malformed responses | Family-service failures are denied rather than treated as permission. Identifiers missing from malformed child lists, ambiguous local accounts and invalid eligibility data also fail. Handled resolver failures now use the same public denial in the thread-view methods. | No success-shaped authorization fallback established. Upstream log content/access remains a separate audit boundary. |
| SQL/SOQL injection through IDs/person selectors | The inspected relevant data lookups use bound values and thread IDs are type-validated. | No injection path established in the inspected feature. This is not a complete injection audit of installed packages. |
| Request flooding/timing inference | No rate-limit or timing-resistance assessment was performed. | Monitor sensitive endpoint probing and service-call volume; do not describe uniform error text as complete resistance to enumeration. |

## Endpoint coverage inventory

References below point to local source unless explicitly marked installed.
Lines are a snapshot of the reviewed working tree.

| Controller / methods | Returned information or effect | Server-side boundary / outcome |
|----------------------|--------------------------------|--------------------------------|
| [stoThreadView](force-app/main/default/classes/stoThreadView.cls), lines 2-24: `getThreadView`, `markAsRead` | Thread metadata, grouped messages and reply context; or read-state update. | ID/type validation; actual-owner resolution; external person/account authorization; represented sharing bypass only after verification. Reviewed authorization failures now use a uniform handled denial. |
| [stoPersonContext](force-app/main/default/classes/stoPersonContext.cls), lines 90-97: `getRepresentableChildren` | Eligible child label/age, Account ID and person identifier. | No caller-supplied parent; child list from service for current actor. No per-child `kanRepresentere` call on the listing itself. Subsequent represented operations must verify independently. |
| [stoInboxHelper](force-app/main/default/classes/stoInboxHelper.cls), lines 8-19, 116-126: `getAccessibleInbox`, `getAccessibleOpenThreadsForPerson` | Thread cards/counts/previews; accessible inbox also contains conversation-note text. | Selected account authorized before query; own sharing or verified represented-account query. Existing ConversationNote listing is in scope; future ConversationNote detail retrieval is not implemented or approved by this review. |
| [stoInboxHelper](force-app/main/default/classes/stoInboxHelper.cls), lines 206-320: `getThreads`, `getRecentThreads` | Own-account thread cards and notes. | Pre-existing sharing-context queries bind current user's Account ID, but do not use strict person/contact validation. Review accountless/guest behavior with deployed permissions. |
| [stoInboxHelper](force-app/main/default/classes/stoInboxHelper.cls), lines 408-427: `markAsRead` | Conversation-note read-state update. | Pre-existing sharing-only lookup/update; no current parental check. Included as an adjacent legacy boundary, not a newly added thread endpoint. |
| [stoHelperClass](force-app/main/default/classes/stoHelperClass.cls), lines 94-123: open-thread methods | Own or represented open-thread cards. | Own identity binding; account route delegates to guarded inbox helper; person-identifier route requires verification before represented account lookup. |
| [stoHelperClass](force-app/main/default/classes/stoHelperClass.cls), lines 54-78: `createThread`, `createThreadWithCaseV2` | Creates thread and original message. | Delegates to validated service, current-actor identity, representation policy/verification and server-side quotas. Sender is the authenticated actor, subject is the verified represented person; failed writes roll back. |
| [stoHelperClass](force-app/main/default/classes/stoHelperClass.cls), lines 125-175: `closeThread`, `getThread` | Closure or thread metadata. | Pre-existing sharing-based self-access. Closure additionally encounters original-sender trigger checks. Parental representation does not grant visibility through these routes. |
| [stoHelperClass](force-app/main/default/classes/stoHelperClass.cls), lines 177-203: `putCloseIntent`, `getCloseIntent` | Current-user intent update or Boolean. | Current-user identity/account bound; counts recomputed server-side. The client cannot authorize closure by supplying a count. |
| [stoReplyContext](force-app/main/default/classes/stoReplyContext.cls), lines 19-68: `getReplyContext`, `getReplyRecipientFirstName` | Reply rights, sender/represented names/labels, recipient first name. | Sharing-visible thread; recipient also requires visible Contact. Self-access under the clarified sharing model. The extracted `fromThread` helper is not Aura-enabled. |
| Installed `CRM_MessageHelperExperience`, lines 6-101 | Raw/grouped messages, mark-read, reply creation. | Sharing-based self-access; reply sender bound to current user and subject to separate sender guard. No cross-account access established under the clarified sharing model. |
| [stoHelperClass](force-app/main/default/classes/stoHelperClass.cls), lines 4-48, 80-92: reference-data methods | Code maps, themes, representation-policy Boolean and FAQ/news content. | No arbitrary person/user lookup parameter identified. Reference-data/policy access, not personal-content authorization. |

Public helper classes/methods and `@AuraEnabled` DTO properties are not
independently callable Apex methods. Private represented-reader helpers cannot
be called directly from the browser. UI state and hidden buttons are not
authorization controls.

## Error, log and deployed-access boundaries

- Installed parental controller/service source was inspected. Non-success and
  malformed responses fail closed; verification false/missing is denial.
  Child-list 204/404 is treated as no children.
- Parental-controller errors use correlation IDs. HTTP-error logging includes
  upstream response bodies. Actual response-body contents, log retention/access
  controls, `ApiController` internals and remote authorization correctness were
  not audited. Ensure logs do not unnecessarily retain person identifiers or
  message-like content.
- Some installed legacy message methods forward exception messages, and some
  query/DML failures escape local sanitization. No concrete additional
  personal-data leak from these error bodies was established, but inspect them
  before offering broad non-disclosure assurances.
- The permission set grants several legacy controllers as well as the new one.
  Audit all assignments, guest profiles, other permission sets, API channels and
  sharing automation. A JavaScript migration does not remove server access.
- Original-sender handlers are configured active with bypass disallowed in local
  custom metadata. Actual installed trigger-framework execution and all
  production bypass mechanisms were not independently validated.

## Validation and recommended order of work

The targeted remediation passed 101 Apex tests in a deployment dry run. Earlier
implementation validation also passed 7 relevant UI tests; no UI code changed
for this remediation. These results cover the asserted regression behavior,
not every security property or deployment configuration.

Existing source tests cover authorized unshared-child reads, unrelated denial,
service failure, revocation through the new endpoint despite a retained share,
self shared/unshared access, eligibility and mark-read. They do not establish
production cross-account shares: the retained-share fixtures are synthetic
defense-in-depth cases. Additional coverage can verify the actual own-account
sharing configuration and rejection of unrelated IDs through self-access APIs.

Recommended order:

1. Completed locally: normalize the reviewed missing/unauthorized and handled
   authorization-service failures for both new methods. Deploy through the
   normal release process.
2. Preserve and regression-test own-account-only external sharing, including
   rejection of unrelated/child thread IDs through self-access APIs.
3. Add represented-access revocation, guest/non-person, response-equivalence
   and read/write side-effect tests.
4. Review data minimization and upstream error/log handling.
5. Apply the same server-side boundary to future ConversationNote detail
   endpoints. Reuse trusted identity/relationship logic for representation;
   distinguish it from legitimate sharing-based self-access. An authorized
   parent component alone is not server-side authority.

The remediation is local and validated with a deployment dry run; no commits or
persistent org deployments were made.
