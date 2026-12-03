// Exercises the real eligibility query with isolated Person Accounts and mocked service responses, never live callouts.
@isTest
public with sharing class stoPersonContextTest {
    private static final String PARENT_IDENT = '12345678910';
    private static final String FIRST_CHILD_IDENT = '12345678904';
    private static final String SECOND_CHILD_IDENT = '12345678905';
    private static final String UNRETURNED_CHILD_IDENT = '12345678906';
    private static final String UNSHARED_CHILD_IDENT = '12345678907';
    private static final String BUSINESS_IDENT = '12345678990';
    private static final String UNKNOWN_IDENT = '12345678999';

    private class BarnMock implements HttpCalloutMock {
        private Integer statusCode;
        private String responseBody;
        public Integer calls = 0;

        public BarnMock(Integer statusCode, String responseBody) {
            this.statusCode = statusCode;
            this.responseBody = responseBody;
        }

        public HttpResponse respond(HttpRequest request) {
            calls++;
            Assert.areEqual('POST', request.getMethod());
            Assert.isTrue(request.getEndpoint().endsWith('/api/foreldreansvar/barn'));
            Map<String, Object> payload = (Map<String, Object>) JSON.deserializeUntyped(request.getBody());
            Assert.areEqual(new Set<String>{ 'ident' }, payload.keySet());
            Assert.areEqual(PARENT_IDENT, payload.get('ident'), 'The service must receive the authenticated parent');

            HttpResponse response = new HttpResponse();
            response.setStatusCode(statusCode);
            response.setHeader('Content-Type', 'application/json');
            if (responseBody != null) {
                response.setBody(responseBody);
            }
            return response;
        }
    }

    private class VerificationMock implements HttpCalloutMock {
        private Integer statusCode;
        private String responseBody;
        public Integer calls = 0;
        public String childIdentifier = FIRST_CHILD_IDENT;

        public VerificationMock(Integer statusCode, String responseBody) {
            this.statusCode = statusCode;
            this.responseBody = responseBody;
        }

        public HttpResponse respond(HttpRequest request) {
            calls++;
            Assert.areEqual('POST', request.getMethod());
            Assert.isTrue(request.getEndpoint().endsWith('/api/foreldreansvar/verifiser'));
            Map<String, Object> payload = (Map<String, Object>) JSON.deserializeUntyped(request.getBody());
            Assert.areEqual(new Set<String>{ 'forelderIdent', 'barnIdent' }, payload.keySet());
            Assert.areEqual(PARENT_IDENT, payload.get('forelderIdent'), 'Verify the authenticated parent');
            Assert.areEqual(childIdentifier, payload.get('barnIdent'));
            HttpResponse response = new HttpResponse();
            response.setStatusCode(statusCode);
            response.setHeader('Content-Type', 'application/json');
            if (responseBody != null) {
                response.setBody(responseBody);
            }
            return response;
        }
    }

    private class FamilyMock implements HttpCalloutMock {
        public BarnMock listing;
        public VerificationMock verification;

        public FamilyMock(List<String> childIdents, Boolean canRepresent) {
            listing = new BarnMock(200, barnBody(childIdents));
            verification = new VerificationMock(200, '{"kanRepresentere":' + canRepresent + '}');
        }

        public HttpResponse respond(HttpRequest request) {
            return request.getEndpoint().endsWith('/barn') ? listing.respond(request) : verification.respond(request);
        }
    }

    @TestSetup
    static void setup() {
        List<Profile> fixtureProfiles = [
            SELECT Id
            FROM Profile
            WHERE
                Name = 'STO Test Community Login Profile'
                AND UserType = 'PowerCustomerSuccess'
                AND PermissionsViewAllData = FALSE
        ];
        Assert.areEqual(
            1,
            fixtureProfiles.size(),
            'Deploy the community test profile from force-app/test/profiles before running these tests'
        );
        PermissionSet fixtureAccess = new PermissionSet(
            Name = 'STO_Person_Context_Test_Access',
            Label = 'STO person context test access'
        );
        insert fixtureAccess;
        // Person Accounts require Contact read access before Account read access can be granted.
        insert new ObjectPermissions(ParentId = fixtureAccess.Id, SObjectType = 'Contact', PermissionsRead = true);
        insert new List<ObjectPermissions>{
            new ObjectPermissions(ParentId = fixtureAccess.Id, SObjectType = 'Account', PermissionsRead = true),
            new ObjectPermissions(ParentId = fixtureAccess.Id, SObjectType = 'Person__c', PermissionsRead = true),
            new ObjectPermissions(
                ParentId = fixtureAccess.Id,
                SObjectType = 'Thread__c',
                PermissionsRead = true,
                PermissionsCreate = true
            )
        };
        List<FieldPermissions> fixtureFields = new List<FieldPermissions>();
        for (
            String field : new List<String>{
                'Account.CRM_Person__c',
                'Account.INT_PersonIdent__c',
                'Person__c.INT_DateOfBirth__c',
                'Person__c.INT_Confidential__c'
            }
        ) {
            fixtureFields.add(
                new FieldPermissions(
                    ParentId = fixtureAccess.Id,
                    SObjectType = field.substringBefore('.'),
                    Field = field,
                    PermissionsRead = true
                )
            );
        }
        for (
            String field : new List<String>{
                'Thread__c.CRM_Contact__c',
                'Thread__c.CRM_Account__c',
                'Thread__c.CRM_Thread_Type__c',
                'Thread__c.STO_Category__c'
            }
        ) {
            fixtureFields.add(
                new FieldPermissions(
                    ParentId = fixtureAccess.Id,
                    SObjectType = 'Thread__c',
                    Field = field,
                    PermissionsRead = true,
                    PermissionsEdit = true
                )
            );
        }
        insert fixtureFields;
        UserRole ownerRole = new UserRole(Name = 'STO context ' + STO_TestDataFactory.generateRandomString(8));
        insert ownerRole;
        User owner = (User) STO_TestDataFactory.createRecord(
            new User(
                UserRoleId = ownerRole.Id,
                ProfileId = UserInfo.getProfileId(),
                TimeZoneSidKey = UserInfo.getTimeZone().getID()
            )
        );
        System.runAs(owner) {
            STO_TestDataFactory.createRecordList(
                new List<SObject>{
                    person(PARENT_IDENT, 'Parent', 35),
                    person(FIRST_CHILD_IDENT, 'Alpha', 8),
                    person(SECOND_CHILD_IDENT, 'Bravo', 12),
                    person(UNRETURNED_CHILD_IDENT, 'Unreturned', 7),
                    person(UNSHARED_CHILD_IDENT, 'Unshared', 9)
                }
            );
            Account firstChild = account(FIRST_CHILD_IDENT);
            Map<Id, Schema.RecordTypeInfo> accountRecordTypes = Account.SObjectType.getDescribe()
                .getRecordTypeInfosById();
            Id businessRecordTypeId;
            for (RecordType recordType : [
                SELECT Id
                FROM RecordType
                WHERE SObjectType = 'Account' AND IsPersonType = FALSE AND IsActive = TRUE
            ]) {
                if (accountRecordTypes.get(recordType.Id).isAvailable()) {
                    businessRecordTypeId = recordType.Id;
                    break;
                }
            }
            Assert.isNotNull(
                businessRecordTypeId,
                'The fixture owner must have an available business Account record type'
            );
            insert new Account(
                Name = 'Business candidate',
                RecordTypeId = businessRecordTypeId,
                INT_PersonIdent__c = BUSINESS_IDENT,
                CRM_Person__c = firstChild.CRM_Person__c
            );
            Account parentAccount = account(PARENT_IDENT);
            update new Account(Id = parentAccount.Id, OwnerId = owner.Id);
            User parent = new User(
                Username = 'sto.context.' + UserInfo.getOrganizationId() + '.' + parentAccount.Id + '@example.test',
                Email = 'parent@example.test',
                LastName = 'Parent',
                Alias = 'stoctx',
                CommunityNickname = 'sto-context-' + parentAccount.Id,
                ProfileId = fixtureProfiles[0].Id,
                ContactId = parentAccount.PersonContactId,
                TimeZoneSidKey = owner.TimeZoneSidKey,
                LocaleSidKey = 'no_NO',
                EmailEncodingKey = 'UTF-8',
                LanguageLocaleKey = 'no'
            );
            // Setup-record DML is isolated with runAs, as in the existing community-user tests.
            System.runAs(new User(Id = owner.Id)) {
                insert parent;
                // Schema access does not grant record access; the explicit Read shares below remain required.
                insert new List<PermissionSetAssignment>{
                    new PermissionSetAssignment(AssigneeId = parent.Id, PermissionSetId = fixtureAccess.Id),
                    new PermissionSetAssignment(
                        AssigneeId = parent.Id,
                        PermissionSetId = [SELECT Id FROM PermissionSet WHERE Name = 'STO_Experience' LIMIT 1]
                        .Id
                    )
                };
            }
            insert new API_Controller_Mock_Settings__c(
                SetupOwnerId = parent.Id,
                Use_Mock__c = false,
                Status__c = 'OK',
                Status_Code__c = '200'
            );

            Set<String> sharedIdents = new Set<String>{
                FIRST_CHILD_IDENT,
                SECOND_CHILD_IDENT,
                UNRETURNED_CHILD_IDENT,
                BUSINESS_IDENT
            };
            List<AccountShare> accountShares = new List<AccountShare>();
            List<Person__Share> personShares = new List<Person__Share>();
            Set<Id> sharedPersonIds = new Set<Id>();
            for (Account candidate : [
                SELECT Id, CRM_Person__c
                FROM Account
                WHERE INT_PersonIdent__c IN :sharedIdents
            ]) {
                accountShares.add(
                    new AccountShare(
                        AccountId = candidate.Id,
                        UserOrGroupId = parent.Id,
                        AccountAccessLevel = 'Read',
                        OpportunityAccessLevel = 'None',
                        CaseAccessLevel = 'None'
                    )
                );
                if (!sharedPersonIds.contains(candidate.CRM_Person__c)) {
                    sharedPersonIds.add(candidate.CRM_Person__c);
                    personShares.add(
                        new Person__Share(
                            ParentId = candidate.CRM_Person__c,
                            UserOrGroupId = parent.Id,
                            AccessLevel = 'Read'
                        )
                    );
                }
            }
            insert accountShares;
            insert personShares;
        }
    }

    private static Person__c person(String ident, String lastName, Integer age) {
        return new Person__c(
            Name = ident,
            INT_FirstName__c = 'Test',
            INT_LastName__c = lastName,
            INT_Sex__c = 'Mann',
            INT_Confidential__c = 'UGRADERT',
            INT_DateOfBirth__c = String.valueOf(Date.today().addYears(-age))
        );
    }

    private static Account account(String ident) {
        return [
            SELECT Id, Name, IsPersonAccount, PersonContactId, INT_PersonIdent__c, CRM_Person__c
            FROM Account
            WHERE INT_PersonIdent__c = :ident
            LIMIT 1
        ];
    }

    private static User parent() {
        Id parentAccountId = account(PARENT_IDENT).Id;
        return [SELECT Id, AccountId, ContactId FROM User WHERE AccountId = :parentAccountId LIMIT 1];
    }

    private static String barnBody(List<String> idents) {
        List<Object> children = new List<Object>();
        for (String ident : idents) {
            children.add(new Map<String, Object>{ 'ident' => ident });
        }
        return JSON.serialize(new Map<String, Object>{ 'barn' => children });
    }

    private static Thread__c threadForView(String ident) {
        Account owner = ident == null ? null : account(ident);
        Thread__c thread = new Thread__c(
            Name = 'Skriv til oss',
            CRM_Account__c = owner?.Id,
            CRM_Contact__c = owner?.PersonContactId,
            CRM_Thread_Type__c = 'STO',
            STO_Category__c = 'Familie',
            RecordTypeId = Thread__c.SObjectType.getDescribe()
                .getRecordTypeInfosByDeveloperName()
                .get('NKS_Thread')
                .getRecordTypeId()
        );
        insert as system thread;
        insert as system new Message__c(
            CRM_Thread__c = thread.Id,
            CRM_From_Contact__c = owner?.PersonContactId,
            CRM_Message_Text__c = 'A message for the thread owner',
            CRM_Type__c = 'Message'
        );
        return thread;
    }

    private static void assertThreadEndpointsUnavailable(Id threadId) {
        for (Boolean markAsRead : new List<Boolean>{ false, true }) {
            try {
                if (markAsRead) {
                    stoThreadView.markAsRead(threadId);
                } else {
                    stoThreadView.getThreadView(threadId);
                }
                Assert.fail('Denied thread operations must not return data or succeed');
            } catch (AuraHandledException expected) {
                Assert.areEqual('Thread not found or unavailable.', expected.getMessage());
            }
        }
    }

    @IsTest
    static void verifiedParentCanReadUnsharedThreadAndMessages() {
        User viewer = parent();
        Thread__c thread = threadForView(FIRST_CHILD_IDENT);
        FamilyMock mock = new FamilyMock(new List<String>{ FIRST_CHILD_IDENT }, true);
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        System.runAs(viewer) {
            Assert.areEqual(0, [SELECT COUNT() FROM Thread__c WHERE Id = :thread.Id]);
            stoThreadView.ViewData view = stoThreadView.getThreadView(thread.Id);
            Assert.areEqual(thread.Id, view.thread.Id);
            Assert.areEqual('group', view.messageGroups[0].type);
            Assert.areEqual(
                'A message for the thread owner',
                view.messageGroups[0].groupMessages[0].message.CRM_Message_Text__c
            );
            Assert.isFalse(view.replyContext.canReply, 'Reading does not grant another sender reply rights');
            Assert.areEqual(1, mock.listing.calls);
            Assert.areEqual(1, mock.verification.calls);
            mock.verification.responseBody = '{"kanRepresentere":false}';
            try {
                stoThreadView.getThreadView(thread.Id);
                Assert.fail('Every retrieval must reverify the relationship');
            } catch (AuraHandledException expected) {
                Assert.areEqual('Thread not found or unavailable.', expected.getMessage());
                Assert.areEqual(2, mock.verification.calls);
            }
        }
        Test.stopTest();
    }

    @IsTest
    static void threadEndpointsHideMissingAccountlessAndUnrelatedThreads() {
        User viewer = parent();
        Thread__c thread = threadForView(UNRETURNED_CHILD_IDENT);
        Thread__c accountless = threadForView(null);
        Thread__c missing = threadForView(SECOND_CHILD_IDENT);
        delete missing;
        FamilyMock mock = new FamilyMock(new List<String>{ FIRST_CHILD_IDENT }, true);
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        System.runAs(viewer) {
            assertThreadEndpointsUnavailable(missing.Id);
            assertThreadEndpointsUnavailable(accountless.Id);
            assertThreadEndpointsUnavailable(thread.Id);
        }
        Test.stopTest();
        Assert.areEqual(0, mock.verification.calls);
        Assert.areEqual(
            0,
            [
                SELECT COUNT()
                FROM Message__c
                WHERE CRM_Thread__c IN :new Set<Id>{ thread.Id, accountless.Id } AND CRM_Read__c = TRUE
            ],
            'Denied requests must not change read state'
        );
    }

    @IsTest
    static void threadReadFailsClosedWhenVerificationServiceFails() {
        User viewer = parent();
        Thread__c thread = threadForView(FIRST_CHILD_IDENT);
        FamilyMock mock = new FamilyMock(new List<String>{ FIRST_CHILD_IDENT }, true);
        mock.verification.statusCode = 503;
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        System.runAs(viewer) {
            assertThreadEndpointsUnavailable(thread.Id);
        }
        Test.stopTest();
        Assert.areEqual(2, mock.verification.calls);
        Assert.isFalse([SELECT CRM_Read__c FROM Message__c WHERE CRM_Thread__c = :thread.Id].CRM_Read__c);
    }

    @IsTest
    static void threadEndpointsHideChildListingFailure() {
        User viewer = parent();
        Thread__c thread = threadForView(FIRST_CHILD_IDENT);
        FamilyMock mock = new FamilyMock(new List<String>{ FIRST_CHILD_IDENT }, true);
        mock.listing.statusCode = 503;
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        System.runAs(viewer) {
            assertThreadEndpointsUnavailable(thread.Id);
        }
        Test.stopTest();
        Assert.areEqual(2, mock.listing.calls);
        Assert.areEqual(0, mock.verification.calls);
        Assert.isFalse([SELECT CRM_Read__c FROM Message__c WHERE CRM_Thread__c = :thread.Id].CRM_Read__c);
    }

    @IsTest
    static void threadEndpointsHideInvalidChildListing() {
        User viewer = parent();
        Thread__c thread = threadForView(FIRST_CHILD_IDENT);
        FamilyMock mock = new FamilyMock(new List<String>{ FIRST_CHILD_IDENT }, true);
        mock.listing.responseBody = '{"barn":[{}]}';
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        System.runAs(viewer) {
            assertThreadEndpointsUnavailable(thread.Id);
        }
        Test.stopTest();
        Assert.areEqual(2, mock.listing.calls);
        Assert.areEqual(0, mock.verification.calls);
        Assert.isFalse([SELECT CRM_Read__c FROM Message__c WHERE CRM_Thread__c = :thread.Id].CRM_Read__c);
    }

    @IsTest
    static void legacySharingDoesNotBypassRevokedParentalResponsibility() {
        User viewer = parent();
        Thread__c thread = threadForView(FIRST_CHILD_IDENT);
        insert new Thread__Share(ParentId = thread.Id, UserOrGroupId = viewer.Id, AccessLevel = 'Read');
        FamilyMock mock = new FamilyMock(new List<String>{ FIRST_CHILD_IDENT }, false);
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        System.runAs(viewer) {
            Assert.areEqual(1, [SELECT COUNT() FROM Thread__c WHERE Id = :thread.Id]);
            assertThreadEndpointsUnavailable(thread.Id);
            Assert.areEqual(2, mock.verification.calls);
        }
        Test.stopTest();
        Assert.isFalse([SELECT CRM_Read__c FROM Message__c WHERE CRM_Thread__c = :thread.Id].CRM_Read__c);
    }

    @IsTest
    static void ownThreadDoesNotRequireParentalVerification() {
        User viewer = parent();
        Thread__c thread = threadForView(PARENT_IDENT);
        insert new Thread__Share(ParentId = thread.Id, UserOrGroupId = viewer.Id, AccessLevel = 'Read');
        FamilyMock mock = new FamilyMock(new List<String>(), false);
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        System.runAs(viewer) {
            stoPersonContext.currentUser();
            Integer queriesBefore = Limits.getQueries();
            stoThreadView.ViewData view = stoThreadView.getThreadView(thread.Id);
            Assert.areEqual(
                2,
                Limits.getQueries() - queriesBefore,
                'Own-thread viewing must use one combined thread/reply-context query and one messages query'
            );
            Assert.areEqual(thread.Id, view.thread.Id);
            Assert.areEqual(
                'A message for the thread owner',
                view.messageGroups[0].groupMessages[0].message.CRM_Message_Text__c
            );
            Assert.isTrue(view.replyContext.canReply);
            Assert.areEqual(0, mock.listing.calls);
            Assert.areEqual(0, mock.verification.calls);
        }
        Test.stopTest();
    }

    @IsTest
    static void threadViewReplyContextIgnoresEarlierEventsAndInternalMessages() {
        User viewer = parent();
        Account child = account(FIRST_CHILD_IDENT);
        Thread__c thread = threadForView(PARENT_IDENT);
        Message__c original = [SELECT Id FROM Message__c WHERE CRM_Thread__c = :thread.Id];
        Datetime sent = System.now();
        update new Message__c(Id = original.Id, CRM_Sent_date__c = sent);
        insert new List<Message__c>{
            new Message__c(
                CRM_Thread__c = thread.Id,
                CRM_Message_Text__c = 'Earlier event',
                CRM_Type__c = 'Event',
                CRM_From_Contact__c = child.PersonContactId,
                CRM_Sent_date__c = sent.addMinutes(-2)
            ),
            new Message__c(
                CRM_Thread__c = thread.Id,
                CRM_Message_Text__c = 'Earlier internal message',
                CRM_Type__c = 'Message',
                CRM_Sent_date__c = sent.addMinutes(-1)
            )
        };
        insert new Thread__Share(ParentId = thread.Id, UserOrGroupId = viewer.Id, AccessLevel = 'Read');
        Test.startTest();
        System.runAs(viewer) {
            stoThreadView.ViewData view = stoThreadView.getThreadView(thread.Id);
            Assert.isTrue(view.replyContext.canReply);
            Assert.isFalse(view.replyContext.wasStartedOnBehalfOfOwner);
        }
        Test.stopTest();
    }

    @IsTest
    static void ownThreadFastPathRejectsInvalidViewerIdentity() {
        User viewer = parent();
        Thread__c thread = threadForView(PARENT_IDENT);
        insert new Thread__Share(ParentId = thread.Id, UserOrGroupId = viewer.Id, AccessLevel = 'Read');
        Test.startTest();
        System.runAs(viewer) {
            User cachedViewer = stoPersonContext.currentUser();
            cachedViewer.ContactId = null;
            assertThreadEndpointsUnavailable(thread.Id);
        }
        Test.stopTest();
    }

    @IsTest
    static void ownUnsharedThreadRemainsUnavailable() {
        User viewer = parent();
        Thread__c thread = threadForView(PARENT_IDENT);
        Test.startTest();
        System.runAs(viewer) {
            Assert.areEqual(0, [SELECT COUNT() FROM Thread__c WHERE Id = :thread.Id]);
            try {
                stoThreadView.getThreadView(thread.Id);
                Assert.fail('System-mode queries must still respect sharing for the viewer own threads');
            } catch (AuraHandledException expected) {
                Assert.areEqual('Thread not found or unavailable.', expected.getMessage());
            }
        }
        Test.stopTest();
    }

    @IsTest
    static void verifiedParentCanMarkUnsharedMessagesAsRead() {
        User viewer = parent();
        Thread__c thread = threadForView(FIRST_CHILD_IDENT);
        FamilyMock mock = new FamilyMock(new List<String>{ FIRST_CHILD_IDENT }, true);
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        System.runAs(viewer) {
            stoThreadView.markAsRead(thread.Id);
            Assert.areEqual(1, mock.verification.calls);
        }
        Test.stopTest();
        Message__c message = [
            SELECT CRM_Read__c, CRM_Read_Datetime__c
            FROM Message__c
            WHERE CRM_Thread__c = :thread.Id
        ];
        Assert.isTrue(message.CRM_Read__c);
        Assert.isNotNull(message.CRM_Read_Datetime__c);
    }

    @IsTest
    static void verifiedParentCanReplyToUnsharedChildThreadTheyStarted() {
        User viewer = parent();
        Thread__c thread = lookupThread(account(FIRST_CHILD_IDENT), 'Familie', 'STO', false);
        insert as system new Message__c(
            CRM_Thread__c = thread.Id,
            CRM_Message_Text__c = 'Started by the parent',
            CRM_From_Contact__c = viewer.ContactId,
            CRM_Type__c = 'Message'
        );
        Test.setMock(HttpCalloutMock.class, new FamilyMock(new List<String>{ FIRST_CHILD_IDENT }, true));
        Test.startTest();
        System.runAs(viewer) {
            Assert.isTrue(stoThreadView.createThreadMessage(thread.Id, 'Follow-up'));
        }
        Test.stopTest();
        List<Message__c> messages = [
            SELECT CRM_Message_Text__c, CRM_From_Contact__c, CRM_Read__c
            FROM Message__c
            WHERE CRM_Thread__c = :thread.Id
            ORDER BY CreatedDate ASC, Id ASC
        ];
        Assert.areEqual(2, messages.size());
        Message__c reply = messages[1];
        Assert.areEqual('Follow-up', reply.CRM_Message_Text__c);
        Assert.areEqual(viewer.ContactId, reply.CRM_From_Contact__c);
        Assert.isTrue(reply.CRM_Read__c);
    }

    @IsTest
    static void verifiedParentCannotReplyToChildThreadStartedByChild() {
        User viewer = parent();
        Thread__c thread = threadForView(FIRST_CHILD_IDENT);
        Test.setMock(HttpCalloutMock.class, new FamilyMock(new List<String>{ FIRST_CHILD_IDENT }, true));
        Test.startTest();
        System.runAs(viewer) {
            try {
                stoThreadView.createThreadMessage(thread.Id, 'Not the original sender');
                Assert.fail('Only the person who started the conversation may reply');
            } catch (AuraHandledException expected) {
                Assert.areEqual(stoReplyContext.READ_ONLY_MESSAGE, expected.getMessage());
            }
        }
        Test.stopTest();
        Assert.areEqual(1, [SELECT COUNT() FROM Message__c WHERE CRM_Thread__c = :thread.Id]);
    }

    private static Conversation_Note__c noteForView(String ident) {
        Conversation_Note__c note = new Conversation_Note__c(
            CRM_Account__c = ident == null ? null : account(ident).Id,
            CRM_Is_Read__c = false,
            CRM_Created_By_Ident__c = 'A123456',
            CRM_Conversation_Note__c = 'A conversation note for the owner',
            CRM_Date_Time_Registered__c = System.now()
        );
        insert note;
        return [
            SELECT Id, CRM_API_Reference__c, CRM_Registered_Datetime_Formula__c
            FROM Conversation_Note__c
            WHERE Id = :note.Id
        ];
    }

    private static void assertNoteUnavailable(Id noteId) {
        try {
            conversationNoteView.getNoteView(noteId);
            Assert.fail('Denied note requests must not return data');
        } catch (AuraHandledException expected) {
            Assert.areEqual('Conversation note not found or unavailable.', expected.getMessage());
        }
    }

    @IsTest
    static void verifiedParentCanReadUnsharedNotesWithAccountScopedRelatedNotes() {
        User viewer = parent();
        Conversation_Note__c root = noteForView(FIRST_CHILD_IDENT);
        Conversation_Note__c related = noteForView(FIRST_CHILD_IDENT);
        Conversation_Note__c unrelated = noteForView(SECOND_CHILD_IDENT);
        update new List<Conversation_Note__c>{
            new Conversation_Note__c(Id = root.Id, CRM_Henvendelse_BehandlingskjedeId__c = root.CRM_API_Reference__c),
            new Conversation_Note__c(
                Id = related.Id,
                CRM_Henvendelse_BehandlingskjedeId__c = root.CRM_API_Reference__c
            ),
            new Conversation_Note__c(
                Id = unrelated.Id,
                CRM_Henvendelse_BehandlingskjedeId__c = root.CRM_API_Reference__c
            )
        };
        FamilyMock mock = new FamilyMock(new List<String>{ FIRST_CHILD_IDENT }, true);
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        System.runAs(viewer) {
            Assert.areEqual(0, [SELECT COUNT() FROM Conversation_Note__c WHERE Id = :root.Id]);
            conversationNoteView.ViewData view = conversationNoteView.getNoteView(root.Id);
            Assert.isFalse(view.isOwnNote);
            Assert.areEqual(root.Id, view.note.Id);
            Assert.areEqual('A conversation note for the owner', view.note.CRM_Conversation_Note__c);
            Assert.areEqual(root.CRM_Registered_Datetime_Formula__c, view.note.CRM_Registered_Datetime_Formula__c);
            Assert.areEqual(1, view.relatedNotes.size());
            Assert.areEqual(related.Id, view.relatedNotes[0].Id);
            view = conversationNoteView.getNoteView(related.Id);
            Assert.areEqual(1, view.relatedNotes.size());
            Assert.areEqual(root.Id, view.relatedNotes[0].Id);
            Assert.areEqual(2, mock.verification.calls);
        }
        Test.stopTest();
        Conversation_Note__c saved = [
            SELECT CRM_Is_Read__c, CRM_Read_Date__c
            FROM Conversation_Note__c
            WHERE Id = :root.Id
        ];
        Assert.isFalse(saved.CRM_Is_Read__c);
        Assert.isNull(saved.CRM_Read_Date__c);
    }

    @IsTest
    static void noteAccessIsReverifiedAfterRevocation() {
        User viewer = parent();
        Conversation_Note__c note = noteForView(FIRST_CHILD_IDENT);
        insert new Conversation_Note__Share(ParentId = note.Id, UserOrGroupId = viewer.Id, AccessLevel = 'Read');
        FamilyMock mock = new FamilyMock(new List<String>{ FIRST_CHILD_IDENT }, true);
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        System.runAs(viewer) {
            Assert.areEqual(note.Id, conversationNoteView.getNoteView(note.Id).note.Id);
            mock.verification.responseBody = '{"kanRepresentere":false}';
            assertNoteUnavailable(note.Id);
            Assert.areEqual(2, mock.verification.calls);
        }
        Test.stopTest();
        Assert.isFalse([SELECT CRM_Is_Read__c FROM Conversation_Note__c WHERE Id = :note.Id].CRM_Is_Read__c);
    }

    @IsTest
    static void noteEndpointsHideMissingAccountlessAndUnrelatedNotes() {
        User viewer = parent();
        Conversation_Note__c unrelated = noteForView(UNRETURNED_CHILD_IDENT);
        Conversation_Note__c accountless = noteForView(null);
        Conversation_Note__c missing = noteForView(SECOND_CHILD_IDENT);
        delete missing;
        Test.setMock(HttpCalloutMock.class, new FamilyMock(new List<String>{ FIRST_CHILD_IDENT }, true));
        Test.startTest();
        System.runAs(viewer) {
            assertNoteUnavailable(unrelated.Id);
            assertNoteUnavailable(accountless.Id);
            assertNoteUnavailable(missing.Id);
        }
        Test.stopTest();
        Assert.areEqual(
            0,
            [
                SELECT COUNT()
                FROM Conversation_Note__c
                WHERE Id IN :new Set<Id>{ unrelated.Id, accountless.Id } AND CRM_Is_Read__c = TRUE
            ]
        );
    }

    @IsTest
    static void noteEndpointsFailClosedWhenVerificationFails() {
        User viewer = parent();
        Conversation_Note__c note = noteForView(FIRST_CHILD_IDENT);
        FamilyMock mock = new FamilyMock(new List<String>{ FIRST_CHILD_IDENT }, true);
        mock.verification.statusCode = 503;
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        System.runAs(viewer) {
            assertNoteUnavailable(note.Id);
        }
        Test.stopTest();
        Assert.isFalse([SELECT CRM_Is_Read__c FROM Conversation_Note__c WHERE Id = :note.Id].CRM_Is_Read__c);
    }

    @IsTest
    static void ownNotesPreserveSharingWithoutParentalVerification() {
        User viewer = parent();
        Conversation_Note__c visible = noteForView(PARENT_IDENT);
        Conversation_Note__c hidden = noteForView(PARENT_IDENT);
        update new Conversation_Note__c(
            Id = visible.Id,
            CRM_Henvendelse_BehandlingskjedeId__c = visible.CRM_API_Reference__c
        );
        insert new Conversation_Note__Share(ParentId = visible.Id, UserOrGroupId = viewer.Id, AccessLevel = 'Read');
        FamilyMock mock = new FamilyMock(new List<String>(), false);
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        System.runAs(viewer) {
            Assert.areEqual(0, [SELECT COUNT() FROM Conversation_Note__c WHERE Id = :hidden.Id]);
            stoPersonContext.currentUser();
            Integer queriesBefore = Limits.getQueries();
            conversationNoteView.ViewData view = conversationNoteView.getNoteView(visible.Id);
            Assert.areEqual(
                2,
                Limits.getQueries() - queriesBefore,
                'Own-note viewing must use only the note query and the related-notes query'
            );
            Assert.areEqual(visible.Id, view.note.Id);
            Assert.isTrue(view.isOwnNote);
            assertNoteUnavailable(hidden.Id);
            Assert.areEqual(0, mock.listing.calls);
            Assert.areEqual(0, mock.verification.calls);
        }
        Test.stopTest();
    }

    @IsTest
    static void ownNoteFastPathRejectsInvalidViewerIdentity() {
        User viewer = parent();
        Conversation_Note__c note = noteForView(PARENT_IDENT);
        insert new Conversation_Note__Share(ParentId = note.Id, UserOrGroupId = viewer.Id, AccessLevel = 'Read');
        Test.startTest();
        System.runAs(viewer) {
            User cachedViewer = stoPersonContext.currentUser();
            cachedViewer.ContactId = null;
            assertNoteUnavailable(note.Id);
        }
        Test.stopTest();
    }

    @IsTest
    static void noteEndpointsRejectInvalidIds() {
        Test.startTest();
        for (String invalidId : new List<String>{ null, '', 'not-an-id', UserInfo.getUserId() }) {
            try {
                conversationNoteView.getNoteView(invalidId);
                Assert.fail('A conversation note ID is required');
            } catch (AuraHandledException expected) {
                Assert.areEqual('A valid conversation note ID is required.', expected.getMessage());
            }
        }
        Test.stopTest();
    }

    private static void assertReturnedAccounts(List<stoPersonContext.PersonOption> options, Set<String> idents) {
        Map<Id, Account> expectedAccounts = new Map<Id, Account>(new FixtureAccounts().find(idents));
        Assert.areEqual(idents.size(), expectedAccounts.size(), 'All expected test accounts must be accessible');
        Assert.areEqual(expectedAccounts.size(), options.size(), 'Return only matching eligible Person Accounts');
        Set<Id> actualAccountIds = new Set<Id>();
        for (stoPersonContext.PersonOption option : options) {
            actualAccountIds.add(option.value);
            Assert.isTrue(expectedAccounts.containsKey(option.value), 'Do not expose another account');
            Assert.areEqual(expectedAccounts.get(option.value).CRM_Person__r.Name, option.representedPersonIdentifier);
        }
        Assert.areEqual(expectedAccounts.keySet(), actualAccountIds);
    }

    // Expected accounts are read independently of the parent's record sharing, like the code under test.
    private without sharing class FixtureAccounts {
        public List<Account> find(Set<String> idents) {
            return [
                SELECT Id, CRM_Person__r.Name
                FROM Account
                WHERE IsPersonAccount = TRUE AND CRM_Person__r.Name IN :idents
                WITH SYSTEM_MODE
            ];
        }
    }

    @isTest
    static void validBarnMatchesAccountsAndCachesResponseTest() {
        User viewer = parent();
        Account firstChild = account(FIRST_CHILD_IDENT);
        BarnMock mock = new BarnMock(
            200,
            barnBody(
                new List<String>{
                    SECOND_CHILD_IDENT,
                    FIRST_CHILD_IDENT,
                    FIRST_CHILD_IDENT,
                    UNKNOWN_IDENT,
                    BUSINESS_IDENT,
                    UNSHARED_CHILD_IDENT
                }
            )
        );
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        System.runAs(viewer) {
            Assert.areEqual(1, [SELECT COUNT() FROM Account WHERE INT_PersonIdent__c = :UNRETURNED_CHILD_IDENT]);
            Assert.isFalse(account(BUSINESS_IDENT).IsPersonAccount);
            Assert.areEqual(0, [SELECT COUNT() FROM Account WHERE INT_PersonIdent__c = :UNSHARED_CHILD_IDENT]);
            List<stoPersonContext.PersonOption> options = stoPersonContext.getRepresentableChildren();
            // The service decides representation, so a child without a record share for the parent is still listed.
            Set<String> expectedIdents = new Set<String>{ FIRST_CHILD_IDENT, SECOND_CHILD_IDENT, UNSHARED_CHILD_IDENT };
            assertReturnedAccounts(options, expectedIdents);
            Assert.areEqual(firstChild.Id, options[0].value, 'Options remain sorted by Salesforce account name');
            Assert.areEqual(firstChild.Name + ' (8 år)', options[0].label);
            assertReturnedAccounts(stoPersonContext.getRepresentableChildren(), expectedIdents);
        }
        Assert.areEqual(1, mock.calls, 'Reuse the service response within the same user transaction');
        Test.stopTest();
    }

    private static void assertNoChildren(Integer statusCode, String body) {
        User viewer = parent();
        BarnMock mock = new BarnMock(statusCode, body);
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        System.runAs(viewer) {
            Assert.areEqual(1, [SELECT COUNT() FROM Account WHERE INT_PersonIdent__c = :FIRST_CHILD_IDENT]);
            assertReturnedAccounts(stoPersonContext.getRepresentableChildren(), new Set<String>());
            assertReturnedAccounts(stoPersonContext.getRepresentableChildren(), new Set<String>());
        }
        Assert.areEqual(1, mock.calls);
        Test.stopTest();
    }

    @isTest
    static void emptyBarnListReturnsNoChildrenTest() {
        assertNoChildren(200, '{"barn":[]}');
    }

    @isTest
    static void unknownChildDoesNotMatchAnAccountTest() {
        assertNoChildren(200, barnBody(new List<String>{ UNKNOWN_IDENT }));
    }

    private static void assertInvalidBarnResponse(String body) {
        User viewer = parent();
        BarnMock mock = new BarnMock(200, body);
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        System.runAs(viewer) {
            try {
                stoPersonContext.getRepresentableChildren();
                Assert.fail('An invalid service response must surface an error, not an empty successful list');
            } catch (AuraHandledException expected) {
                Assert.isNotNull(expected.getMessage());
            }
        }
        Assert.areEqual(1, mock.calls);
        Test.stopTest();
    }

    @isTest
    static void nullChildIsAnErrorTest() {
        assertInvalidBarnResponse('{"barn":[null]}');
    }

    @isTest
    static void missingChildIdentIsAnErrorTest() {
        assertInvalidBarnResponse('{"barn":[{"ident":"12345678904"},{}]}');
    }

    @isTest
    static void blankChildIdentIsAnErrorTest() {
        assertInvalidBarnResponse('{"barn":[{"ident":" "}]}');
    }

    @isTest
    static void serviceFailureIsNotAnEmptySuccessTest() {
        User viewer = parent();
        BarnMock mock = new BarnMock(500, '{"title":"Internal Server Error"}');
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        System.runAs(viewer) {
            try {
                stoPersonContext.getRepresentableChildren();
                Assert.fail('A service failure must surface an error');
            } catch (AuraHandledException expected) {
                Assert.isTrue(expected.getMessage().contains('Kunne ikke hente barn fra nks-foreldreansvar'));
                Assert.isTrue(expected.getMessage().contains('LoggId'));
            }
        }
        Assert.areEqual(1, mock.calls);
        Test.stopTest();
    }

    @isTest
    static void eighteenthBirthdayBoundaryTest() {
        User viewer = parent();
        Person__c child = [SELECT Id, INT_DateOfBirth__c FROM Person__c WHERE Name = :FIRST_CHILD_IDENT];
        BarnMock mock = new BarnMock(200, barnBody(new List<String>{ FIRST_CHILD_IDENT }));
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        System.runAs(viewer) {
            assertReturnedAccounts(stoPersonContext.getRepresentableChildren(), new Set<String>{ FIRST_CHILD_IDENT });
        }
        Date adultBirthDate = Date.today().addYears(-18);
        for (Date birthDate : new List<Date>{ adultBirthDate.addDays(1), adultBirthDate, adultBirthDate.addDays(-1) }) {
            child.INT_DateOfBirth__c = String.valueOf(birthDate);
            update child;
            System.runAs(viewer) {
                assertReturnedAccounts(
                    stoPersonContext.getRepresentableChildren(),
                    birthDate > adultBirthDate ? new Set<String>{ FIRST_CHILD_IDENT } : new Set<String>()
                );
            }
        }
        Assert.areEqual(1, mock.calls, 'Each call rechecks the real eligibility query, not cached test children');
        Test.stopTest();
    }

    @isTest
    static void birthDateMustNotBeFutureOrMissingTest() {
        User viewer = parent();
        Person__c child = [SELECT Id, INT_DateOfBirth__c FROM Person__c WHERE Name = :FIRST_CHILD_IDENT];
        BarnMock mock = new BarnMock(200, barnBody(new List<String>{ FIRST_CHILD_IDENT }));
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        System.runAs(viewer) {
            assertReturnedAccounts(stoPersonContext.getRepresentableChildren(), new Set<String>{ FIRST_CHILD_IDENT });
        }
        for (Date birthDate : new List<Date>{ Date.today(), Date.today().addDays(1), null }) {
            child.INT_DateOfBirth__c = birthDate == null ? null : String.valueOf(birthDate);
            update child;
            System.runAs(viewer) {
                assertReturnedAccounts(
                    stoPersonContext.getRepresentableChildren(),
                    birthDate == Date.today() ? new Set<String>{ FIRST_CHILD_IDENT } : new Set<String>()
                );
            }
        }
        Assert.areEqual(1, mock.calls);
        Test.stopTest();
    }

    @isTest
    static void protectedChildrenAreNotRepresentableTest() {
        User viewer = parent();
        Person__c child = [SELECT Id, INT_Confidential__c FROM Person__c WHERE Name = :FIRST_CHILD_IDENT];
        BarnMock mock = new BarnMock(200, barnBody(new List<String>{ FIRST_CHILD_IDENT }));
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        System.runAs(viewer) {
            assertReturnedAccounts(stoPersonContext.getRepresentableChildren(), new Set<String>{ FIRST_CHILD_IDENT });
        }
        for (String confidentiality : new List<String>{ 'FORTROLIG', 'STRENGT_FORTROLIG', 'UGRADERT' }) {
            child.INT_Confidential__c = confidentiality;
            update child;
            // Protection changes can revoke manual Person shares; restore only the unprotected fixture's access.
            if (
                confidentiality == 'UGRADERT' &&
                [SELECT COUNT() FROM Person__Share WHERE ParentId = :child.Id AND UserOrGroupId = :viewer.Id] == 0
            ) {
                insert new Person__Share(ParentId = child.Id, UserOrGroupId = viewer.Id, AccessLevel = 'Read');
            }
            System.runAs(viewer) {
                assertReturnedAccounts(
                    stoPersonContext.getRepresentableChildren(),
                    confidentiality == 'UGRADERT' ? new Set<String>{ FIRST_CHILD_IDENT } : new Set<String>()
                );
            }
        }
        Assert.areEqual(1, mock.calls);
        Test.stopTest();
    }

    private static stoHelperClass.ThreadData representedThreadData() {
        stoHelperClass.ThreadData info = new stoHelperClass.ThreadData();
        info.representedPersonIdentifier = FIRST_CHILD_IDENT;
        info.type = 'STO';
        info.theme = 'Familie';
        info.inboxTitle = 'Skriv til oss';
        info.inboxTheme = 'Familie og barn';
        info.msgText = 'A message on behalf of the child';
        info.medskriv = true;
        return info;
    }

    @isTest
    static void representationUsesAuthenticatedParentTest() {
        User viewer = parent();
        Account child = account(FIRST_CHILD_IDENT);
        VerificationMock mock = new VerificationMock(200, '{"kanRepresentere":true}');
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        System.runAs(viewer) {
            stoPersonContext.AccountIdentity identity = stoPersonContext.resolveThreadAccountIdentity(
                FIRST_CHILD_IDENT
            );
            Assert.areEqual(child.Id, identity.accountId);
            Assert.areEqual(child.PersonContactId, identity.contactId);
            Assert.areEqual(FIRST_CHILD_IDENT, identity.personIdentifier);
        }
        Assert.areEqual(1, mock.calls);
        Test.stopTest();
    }

    @isTest
    static void negativeVerificationPreventsThreadCreationTest() {
        User viewer = parent();
        VerificationMock mock = new VerificationMock(200, '{"kanRepresentere":false}');
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        System.runAs(viewer) {
            try {
                stoHelperClass.createThread(representedThreadData());
                Assert.fail('A negative verification must prevent child submission');
            } catch (stoHelperClass.NoParentalResponsibilityException expected) {
                Assert.areEqual(0, [SELECT COUNT() FROM Thread__c]);
                Assert.areEqual(0, [SELECT COUNT() FROM Message__c]);
            }
        }
        Assert.areEqual(1, mock.calls);
        Test.stopTest();
    }

    @isTest
    static void listedChildStillRequiresApprovalAtSubmissionTest() {
        User viewer = parent();
        Test.startTest();
        System.runAs(viewer) {
            Test.setMock(HttpCalloutMock.class, new BarnMock(200, barnBody(new List<String>{ FIRST_CHILD_IDENT })));
            Assert.areEqual(1, stoPersonContext.getRepresentableChildren().size());
            VerificationMock verification = new VerificationMock(200, '{"kanRepresentere":false}');
            Test.setMock(HttpCalloutMock.class, verification);
            try {
                stoHelperClass.createThread(representedThreadData());
                Assert.fail('A cached child listing must not replace submission-time approval.');
            } catch (stoHelperClass.NoParentalResponsibilityException expected) {
                Assert.areEqual(0, [SELECT COUNT() FROM Thread__c]);
                Assert.areEqual(0, [SELECT COUNT() FROM Message__c]);
            }
            Assert.areEqual(1, verification.calls);
        }
        Test.stopTest();
    }

    @isTest
    static void deniedVerificationPreventsRepresentedThreadLookupTest() {
        User viewer = parent();
        VerificationMock mock = new VerificationMock(200, '{"kanRepresentere":false}');
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        System.runAs(viewer) {
            try {
                stoHelperClass.getOpenThreadsForPerson('Familie', 'STO', FIRST_CHILD_IDENT);
                Assert.fail('A negative verification must reject represented thread lookup.');
            } catch (stoHelperClass.NoParentalResponsibilityException expected) {
                Assert.isNotNull(expected.getMessage());
            }
        }
        Assert.areEqual(1, mock.calls);
        Test.stopTest();
    }

    @isTest
    static void verificationFailureHasSafeCorrelatedDiagnosticsTest() {
        User viewer = parent();
        Test.setMock(HttpCalloutMock.class, new VerificationMock(500, '{"error":"unavailable"}'));
        String correlationId;
        Test.startTest();
        System.runAs(viewer) {
            try {
                stoHelperClass.createThread(representedThreadData());
                Assert.fail('Service failure must prevent creation.');
            } catch (AuraHandledException expected) {
                Assert.isTrue(expected.getMessage().contains('LoggId: '));
                correlationId = expected.getMessage().substringAfter('LoggId: ');
                Assert.isNotNull(correlationId);
                Assert.isTrue(String.isNotBlank(correlationId));
                Assert.isFalse(expected.getMessage().contains(PARENT_IDENT));
                Assert.isFalse(expected.getMessage().contains(FIRST_CHILD_IDENT));
                Assert.areEqual(0, [SELECT COUNT() FROM Thread__c]);
                Assert.areEqual(0, [SELECT COUNT() FROM Message__c]);
            }
        }
        Test.getEventBus().deliver();
        Test.stopTest();
        Boolean found = false;
        for (Application_Log__c log : [
            SELECT UUID__c
            FROM Application_Log__c
            WHERE Category__c = 'Foreldreansvar'
        ]) {
            if (log.UUID__c == correlationId) {
                found = true;
            }
        }
        Assert.isTrue(found, 'The user-safe error must correlate to a local diagnostic.');
    }

    @isTest
    static void representedIdentityRequiresUniquePersonAccountTest() {
        User viewer = parent();
        Account child = account(FIRST_CHILD_IDENT);
        Assert.areEqual(child.Id, stoPersonContext.getRepresentedAccountIdentity(FIRST_CHILD_IDENT).accountId);
        Account duplicate = new Account(
            RecordTypeId = [SELECT RecordTypeId FROM Account WHERE Id = :child.Id]
            .RecordTypeId,
            LastName = 'Duplicate child',
            CRM_Person__c = child.CRM_Person__c,
            INT_PersonIdent__c = UNKNOWN_IDENT
        );
        insert duplicate;
        try {
            stoPersonContext.getRepresentedAccountIdentity(FIRST_CHILD_IDENT);
            Assert.fail('Two Person Accounts for one person must not resolve arbitrarily.');
        } catch (stoHelperClass.ChildAccountNotFoundException expected) {
            Assert.isFalse(expected.getMessage().contains(FIRST_CHILD_IDENT));
        }
        Test.setMock(HttpCalloutMock.class, new BarnMock(200, barnBody(new List<String>{ FIRST_CHILD_IDENT })));
        System.runAs(viewer) {
            try {
                stoPersonContext.getRepresentableChildren();
                Assert.fail('Duplicate Person Accounts must not appear as selectable children.');
            } catch (AuraHandledException expected) {
                Assert.isFalse(expected.getMessage().contains(FIRST_CHILD_IDENT));
            }
        }
    }

    @isTest
    static void representedIdentityRechecksLocalEligibilityTest() {
        Person__c child = [
            SELECT Id, INT_DateOfBirth__c, INT_Confidential__c
            FROM Person__c
            WHERE Name = :FIRST_CHILD_IDENT
        ];
        List<Person__c> ineligibleVersions = new List<Person__c>{
            new Person__c(Id = child.Id, INT_DateOfBirth__c = String.valueOf(Date.today().addYears(-18))),
            new Person__c(Id = child.Id, INT_DateOfBirth__c = String.valueOf(Date.today().addDays(1))),
            new Person__c(Id = child.Id, INT_DateOfBirth__c = null),
            new Person__c(
                Id = child.Id,
                INT_DateOfBirth__c = child.INT_DateOfBirth__c,
                INT_Confidential__c = 'FORTROLIG'
            )
        };
        for (Person__c version : ineligibleVersions) {
            update version;
            try {
                stoPersonContext.getRepresentedAccountIdentity(FIRST_CHILD_IDENT);
                Assert.fail('Local eligibility must still be enforced after remote approval.');
            } catch (stoHelperClass.ChildAccountNotFoundException expected) {
                Assert.isNotNull(expected.getMessage());
            }
        }
    }

    @isTest
    static void verifiedIdentityResolutionDoesNotGrantListingAccessTest() {
        User viewer = parent();
        Account child = account(UNSHARED_CHILD_IDENT);
        VerificationMock mock = new VerificationMock(200, '{"kanRepresentere":true}');
        mock.childIdentifier = UNSHARED_CHILD_IDENT;
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        System.runAs(viewer) {
            Assert.areEqual(0, [SELECT COUNT() FROM Account WHERE Id = :child.Id]);
            stoPersonContext.AccountIdentity identity = stoPersonContext.resolveThreadAccountIdentity(
                UNSHARED_CHILD_IDENT
            );
            Assert.areEqual(child.Id, identity.accountId);
            Assert.areEqual(child.PersonContactId, identity.contactId);
            Assert.areEqual(0, [SELECT COUNT() FROM Account WHERE Id = :child.Id]);
            Assert.areEqual(0, inboxHelper.getOpenThreadsForAccount('Familie', 'STO', identity.accountId).size());
        }
        Assert.areEqual(1, mock.calls);
        Test.stopTest();
    }

    @isTest
    static void selfSubmissionSkipsChildVerificationTest() {
        User viewer = parent();
        Test.startTest();
        System.runAs(viewer) {
            stoHelperClass.ThreadData info = representedThreadData();
            info.representedPersonIdentifier = null;
            Thread__c thread = stoHelperClass.createThreadWithCaseV2(
                info.theme,
                info.msgText,
                info.medskriv,
                info.type,
                info.inboxTitle,
                info.inboxTheme,
                info.disabilityCampaign
            );
            Assert.areEqual(viewer.AccountId, thread.CRM_Account__c);
            Assert.areEqual(viewer.ContactId, thread.CRM_Contact__c);
            Assert.areEqual(1, [SELECT COUNT() FROM Message__c WHERE CRM_Thread__c = :thread.Id]);
            Assert.areEqual(0, Limits.getCallouts());
        }
        Test.stopTest();
    }

    @isTest
    static void representedQuotaIncludesThreadsHiddenFromParentTest() {
        User viewer = parent();
        Account child = account(UNSHARED_CHILD_IDENT);
        for (Integer i = 0; i < STO_ThreadPolicy.MAX_THREAD_COUNT_STO; i++) {
            lookupThread(child, 'Familie', 'STO', true);
        }
        VerificationMock mock = new VerificationMock(200, '{"kanRepresentere":true}');
        mock.childIdentifier = UNSHARED_CHILD_IDENT;
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        System.runAs(viewer) {
            Assert.areEqual(0, [SELECT COUNT() FROM Account WHERE Id = :child.Id]);
            Assert.areEqual(0, [SELECT COUNT() FROM Thread__c WHERE CRM_Account__c = :child.Id]);
            Assert.areEqual(
                STO_ThreadPolicy.MAX_THREAD_COUNT_STO,
                STO_ThreadPolicy.countOpenThreads(child.Id, 'Familie', 'STO')
            );
            Assert.isTrue(STO_ThreadPolicy.hasCategoryAtLimit(child.Id));
            stoHelperClass.ThreadData info = representedThreadData();
            info.representedPersonIdentifier = UNSHARED_CHILD_IDENT;
            try {
                stoHelperClass.createThread(info);
                Assert.fail('Hidden conversations must still count towards the represented child quota.');
            } catch (stoHelperClass.MaxThreadLimitReachedException expected) {
                Assert.isNotNull(expected.getMessage());
            }
        }
        Assert.areEqual(1, mock.calls);
        Assert.areEqual(STO_ThreadPolicy.MAX_THREAD_COUNT_STO, [SELECT COUNT() FROM Thread__c]);
        Assert.areEqual(STO_ThreadPolicy.MAX_THREAD_COUNT_STO, [SELECT COUNT() FROM Message__c]);
        Test.stopTest();
    }

    @isTest
    static void representedChildRemainsSubjectButParentIsMessageSenderTest() {
        User viewer = parent();
        Account child = account(FIRST_CHILD_IDENT);
        VerificationMock mock = new VerificationMock(200, '{"kanRepresentere":true}');
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        System.runAs(viewer) {
            stoHelperClass.ThreadData info = representedThreadData();
            Thread__c thread = stoHelperClass.createThread(info);
            Assert.areEqual(child.Id, thread.CRM_Account__c);
            Assert.areEqual(child.PersonContactId, thread.CRM_Contact__c);
            Message__c message = [
                SELECT CRM_From_Contact__c
                FROM Message__c
                WHERE CRM_Thread__c = :thread.Id
                LIMIT 1
            ];
            Assert.areEqual(viewer.ContactId, message.CRM_From_Contact__c);
        }
        Test.stopTest();
    }

    @isTest
    static void representedThreadCanBeCreatedWithoutAccountSharingTest() {
        User viewer = parent();
        Account child = account(UNSHARED_CHILD_IDENT);
        VerificationMock mock = new VerificationMock(200, '{"kanRepresentere":true}');
        mock.childIdentifier = UNSHARED_CHILD_IDENT;
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        System.runAs(viewer) {
            Assert.areEqual(0, [SELECT COUNT() FROM Account WHERE Id = :child.Id]);
            stoHelperClass.ThreadData info = representedThreadData();
            info.representedPersonIdentifier = UNSHARED_CHILD_IDENT;
            Thread__c thread = stoHelperClass.createThread(info);
            Assert.areEqual(child.Id, thread.CRM_Account__c);
            Assert.areEqual(child.PersonContactId, thread.CRM_Contact__c);
        }
        Test.stopTest();
        Message__c message = [
            SELECT CRM_From_Contact__c
            FROM Message__c
            WHERE CRM_Thread__r.CRM_Account__c = :child.Id
        ];
        Assert.areEqual(viewer.ContactId, message.CRM_From_Contact__c);
    }

    @isTest
    static void originalSenderCanWriteToUnsharedChildThreadTest() {
        User viewer = parent();
        Account child = account(UNSHARED_CHILD_IDENT);
        // Owned by the test runner, so the parent has no record access to the child's thread.
        Thread__c thread = lookupThread(child, 'Familie', 'STO', false);
        insert as system new Message__c(
            CRM_Thread__c = thread.Id,
            CRM_Message_Text__c = 'Started by the parent',
            CRM_From_Contact__c = viewer.ContactId,
            CRM_Type__c = 'Message'
        );
        Test.startTest();
        System.runAs(viewer) {
            Assert.areEqual(0, [SELECT COUNT() FROM Thread__c WHERE Id = :thread.Id]);
            Message__c reply = new Message__c(CRM_Thread__c = thread.Id, CRM_Message_Text__c = 'Reply');
            stoReplyContext.checkMessages(new List<Message__c>{ reply });
            Assert.isFalse(reply.hasErrors(), 'The original sender may write without record access to the thread');
        }
        Test.stopTest();
    }

    private static Thread__c lookupThread(Account subject, String category, String type, Boolean withMessage) {
        Id recordTypeId = Thread__c.SObjectType.getDescribe()
            .getRecordTypeInfosByDeveloperName()
            .get('NKS_Thread')
            .getRecordTypeId();
        Thread__c thread = new Thread__c(
            CRM_Account__c = subject.Id,
            CRM_Contact__c = subject.PersonContactId,
            Name = type == 'BTO' ? 'Beskjed til oss' : 'Skriv til oss',
            CRM_Thread_Type__c = type,
            STO_Category__c = category,
            STO_Medskriv__c = true,
            RecordTypeId = recordTypeId
        );
        insert as system thread;
        if (withMessage) {
            Id currentUserContactId = [SELECT ContactId FROM User WHERE Id = :UserInfo.getUserId()].ContactId;
            insert as system new Message__c(
                CRM_Thread__c = thread.Id,
                CRM_Message_Text__c = 'Open thread lookup test',
                CRM_From_Contact__c = currentUserContactId,
                CRM_Type__c = 'Message'
            );
        }
        return thread;
    }

    @isTest
    static void openThreadLookupForSelfFiltersAndPreservesLegacyTypesTest() {
        User viewer = parent();
        Account self = account(PARENT_IDENT);
        System.runAs(viewer) {
            Thread__c sto = lookupThread(self, 'Familie', 'STO', true);
            Thread__c legacy = lookupThread(self, 'Familie', 'STB', true);
            Thread__c bto = lookupThread(self, 'Familie', 'BTO', true);

            Test.startTest();
            List<inboxHelper.thread> threads = stoHelperClass.getAccessibleOpenThreadsForPerson('Familie', 'STO', null);
            Set<Id> actualIds = new Set<Id>();
            for (inboxHelper.thread item : threads) {
                actualIds.add(item.recordId);
                Assert.isNotNull(item.latestmessage);
                Assert.areEqual('Åpen', item.status);
                Assert.isNull(item.inboxSenderLabel, 'The sender does not need a label for their own threads');
            }
            Assert.areEqual(new Set<Id>{ sto.Id, legacy.Id }, actualIds);
            List<inboxHelper.thread> btoThreads = stoHelperClass.getAccessibleOpenThreadsForPerson(
                'Familie',
                'BTO',
                self.Id
            );
            Assert.areEqual(1, btoThreads.size());
            Assert.areEqual(bto.Id, btoThreads[0].recordId);
            Assert.areEqual(3, stoHelperClass.getAccessibleOpenThreadsForPerson('Familie', 'ALL', self.Id).size());
            Assert.areEqual(0, Limits.getCallouts(), 'Self lookup must not call the family service');
            Test.stopTest();
        }
    }

    @isTest
    static void openThreadLookupExcludesClosedOtherCategoryAndOtherPersonTest() {
        User viewer = parent();
        Account self = account(PARENT_IDENT);
        Account child = account(FIRST_CHILD_IDENT);
        System.runAs(viewer) {
            Thread__c closed = lookupThread(self, 'Familie', 'STO', true);
            stoHelperClass.closeThread(closed.Id);
            lookupThread(self, 'Arbeid', 'STO', true);
            lookupThread(child, 'Familie', 'STO', true);
            Test.startTest();
            Assert.areEqual(0, stoHelperClass.getAccessibleOpenThreadsForPerson('Familie', 'STO', null).size());
            Test.stopTest();
        }
    }

    @isTest
    static void allOpenThreadLookupsReturnEmptyListsTest() {
        User viewer = parent();
        System.runAs(viewer) {
            Test.startTest();
            Assert.areEqual(0, stoHelperClass.getAccessibleOpenThreadsForPerson('Familie', 'STO', null).size());
            Assert.areEqual(0, stoHelperClass.getOpenThreads('Familie', 'STO').size());
            Assert.areEqual(0, stoHelperClass.getOpenThreadsForPerson('Familie', 'STO', null).size());
            Assert.areEqual(0, inboxHelper.getAccessibleOpenThreadsForPerson('Familie', 'STO', null).size());
            lookupThread(account(PARENT_IDENT), 'Familie', 'STO', false);
            Assert.areEqual(
                0,
                stoHelperClass.getAccessibleOpenThreadsForPerson('Familie', 'STO', viewer.AccountId).size(),
                'A thread without a displayable message must not leave a null card'
            );
            Assert.areEqual(0, stoHelperClass.getOpenThreads('Familie', 'STO').size());
            Assert.areEqual(0, stoHelperClass.getOpenThreadsForPerson('Familie', 'STO', null).size());
            Test.stopTest();
        }
    }

    @isTest
    static void accountAndIdentifierLookupsHaveIdenticalSenderCardsTest() {
        User viewer = parent();
        Account child = account(FIRST_CHILD_IDENT);
        Thread__c thread = lookupThread(child, 'Familie', 'STO', false);
        insert new Message__c(
            CRM_Thread__c = thread.Id,
            CRM_Message_Text__c = 'Child started this thread',
            CRM_From_Contact__c = child.PersonContactId,
            CRM_Type__c = 'Message'
        );
        insert new Thread__Share(ParentId = thread.Id, UserOrGroupId = viewer.Id, AccessLevel = 'Read');
        Test.startTest();
        System.runAs(viewer) {
            Test.setMock(HttpCalloutMock.class, new FamilyMock(new List<String>{ FIRST_CHILD_IDENT }, true));
            List<inboxHelper.thread> byAccount = inboxHelper.getAccessibleOpenThreadsForPerson(
                'familie',
                'STO',
                child.Id
            );
            Test.setMock(HttpCalloutMock.class, new VerificationMock(200, '{"kanRepresentere":true}'));
            List<inboxHelper.thread> byIdentifier = stoHelperClass.getOpenThreadsForPerson(
                'familie',
                'STO',
                FIRST_CHILD_IDENT
            );
            Assert.areEqual(1, byAccount.size());
            Assert.areEqual(child.Name + ' startet samtalen', byAccount[0].inboxSenderLabel);
            Assert.areEqual(JSON.serialize(byAccount), JSON.serialize(byIdentifier));
        }
        Test.stopTest();
    }

    @isTest
    static void openThreadLookupAuthorizesSelectedChildTest() {
        User viewer = parent();
        Account child = account(UNSHARED_CHILD_IDENT);
        Thread__c childThread = lookupThread(child, 'Familie', 'STO', false);
        insert new Message__c(
            CRM_Thread__c = childThread.Id,
            CRM_Message_Text__c = 'Child started this hidden conversation',
            CRM_From_Contact__c = child.PersonContactId,
            CRM_Type__c = 'Message'
        );
        lookupThread(account(PARENT_IDENT), 'Familie', 'STO', true);
        lookupThread(account(FIRST_CHILD_IDENT), 'Familie', 'STO', true);
        lookupThread(child, 'Helse', 'STO', true);
        lookupThread(child, 'Familie', 'BTO', true);
        lookupThread(child, 'Familie', 'STO', false);
        FamilyMock mock = new FamilyMock(new List<String>{ UNSHARED_CHILD_IDENT }, true);
        mock.verification.childIdentifier = UNSHARED_CHILD_IDENT;
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        System.runAs(viewer) {
            Assert.areEqual(0, [SELECT COUNT() FROM Account WHERE Id = :child.Id]);
            Assert.areEqual(0, [SELECT COUNT() FROM Thread__c WHERE Id = :childThread.Id]);
            List<inboxHelper.thread> threads = stoHelperClass.getAccessibleOpenThreadsForPerson(
                'Familie',
                'STO',
                child.Id
            );
            Assert.areEqual(1, threads.size());
            Assert.areEqual(childThread.Id, threads[0].recordId);
            Assert.areEqual(child.Name + ' startet samtalen', threads[0].inboxSenderLabel);
            Assert.areEqual('Child started this hidden conversation', threads[0].latestmessage.messageText);
            Assert.areEqual(0, [SELECT COUNT() FROM Account WHERE Id = :child.Id]);
            Assert.areEqual(0, [SELECT COUNT() FROM Thread__c WHERE Id = :childThread.Id]);
        }
        Assert.areEqual(1, mock.listing.calls);
        Assert.areEqual(1, mock.verification.calls);
        Test.stopTest();
    }

    @isTest
    static void openThreadLookupRejectsUnrelatedAccountsTest() {
        User viewer = parent();
        Set<Id> rejectedAccountIds = new Set<Id>{ account(UNRETURNED_CHILD_IDENT).Id, account(BUSINESS_IDENT).Id };
        BarnMock mock = new BarnMock(
            200,
            barnBody(new List<String>{ FIRST_CHILD_IDENT, UNSHARED_CHILD_IDENT, BUSINESS_IDENT })
        );
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        System.runAs(viewer) {
            for (Id selectedAccountId : rejectedAccountIds) {
                try {
                    stoHelperClass.getAccessibleOpenThreadsForPerson('Familie', 'STO', selectedAccountId);
                    Assert.fail('Visibility or a caller-supplied ID alone must not authorize a selected person');
                } catch (AuraHandledException error) {
                    Assert.areEqual('Du har ikke tilgang til samtalene for denne personen.', error.getMessage());
                }
            }
        }
        Assert.areEqual(1, mock.calls);
        Test.stopTest();
    }

    @isTest
    static void accountLookupReverifiesPreviouslyListedChildTest() {
        User viewer = parent();
        Id childId = account(FIRST_CHILD_IDENT).Id;
        FamilyMock mock = new FamilyMock(new List<String>{ FIRST_CHILD_IDENT }, false);
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        System.runAs(viewer) {
            Assert.areEqual(1, stoPersonContext.getRepresentableChildren().size());
            try {
                inboxHelper.getAccessibleOpenThreadsForPerson('Familie', 'STO', childId);
                Assert.fail('A previous child listing must not authorize a denied conversation lookup.');
            } catch (stoHelperClass.NoParentalResponsibilityException expected) {
                Assert.isNotNull(expected.getMessage());
            }
        }
        Assert.areEqual(1, mock.listing.calls);
        Assert.areEqual(1, mock.verification.calls);
        Test.stopTest();
    }

    @isTest
    static void inboxReverifiesPreviouslyListedChildTest() {
        User viewer = parent();
        Id childId = account(FIRST_CHILD_IDENT).Id;
        FamilyMock mock = new FamilyMock(new List<String>{ FIRST_CHILD_IDENT }, false);
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        System.runAs(viewer) {
            Assert.areEqual(1, stoPersonContext.getRepresentableChildren().size());
            try {
                inboxHelper.getAccessibleInbox(childId);
                Assert.fail('A previous child listing must not authorize a denied inbox lookup.');
            } catch (stoHelperClass.NoParentalResponsibilityException expected) {
                Assert.isNotNull(expected.getMessage());
            }
        }
        Assert.areEqual(1, mock.listing.calls);
        Assert.areEqual(1, mock.verification.calls);
        Test.stopTest();
    }

    @isTest
    static void selfLookupPreservesSharingTest() {
        User viewer = parent();
        Account self = account(PARENT_IDENT);
        Thread__c hiddenThread = lookupThread(self, 'Familie', 'STO', true);
        Test.startTest();
        System.runAs(viewer) {
            Assert.areEqual(0, [SELECT COUNT() FROM Thread__c WHERE Id = :hiddenThread.Id]);
            Assert.areEqual(0, inboxHelper.getAccessibleOpenThreadsForPerson('Familie', 'STO', null).size());
            Assert.areEqual(0, Limits.getCallouts());
        }
        Test.stopTest();
    }

    @isTest
    static void openThreadLookupDoesNotHideFamilyServiceFailureTest() {
        User viewer = parent();
        Id childId = account(FIRST_CHILD_IDENT).Id;
        Test.setMock(HttpCalloutMock.class, new BarnMock(500, '{"error":"unavailable"}'));
        Test.startTest();
        System.runAs(viewer) {
            try {
                stoHelperClass.getAccessibleOpenThreadsForPerson('Familie', 'STO', childId);
                Assert.fail('A service failure must surface instead of allowing an empty-list submission');
            } catch (Exception expected) {
                Assert.isNotNull(expected.getMessage());
                Assert.isFalse(
                    expected.getMessage()
                        .contains('A service failure must surface instead of allowing an empty-list submission')
                );
            }
        }
        Test.stopTest();
    }

    @isTest
    static void currentUserCacheIsScopedToTheAuthenticatedActor() {
        User parentUser = parent();
        Id originalUserId = UserInfo.getUserId();
        Test.startTest();
        Assert.areEqual(originalUserId, stoPersonContext.currentUser().Id);
        System.runAs(parentUser) {
            Assert.areEqual(parentUser.Id, stoPersonContext.currentUser().Id);
            Assert.areEqual(account(PARENT_IDENT).PersonContactId, stoPersonContext.currentUser().ContactId);
            Integer beforeRepeat = Limits.getQueries();
            stoPersonContext.currentUser();
            stoPersonContext.getCurrentUserAccountIdentity();
            Assert.areEqual(beforeRepeat, Limits.getQueries(), 'Repeated identity reads must not run SOQL');
        }
        Assert.areEqual(originalUserId, stoPersonContext.currentUser().Id);
        Test.stopTest();
    }

    @isTest
    static void personOptionAgeTest() {
        Map<Date, Integer> expectedAges = new Map<Date, Integer>{
            Date.today().addYears(-8).addDays(1) => 7,
            Date.today().addYears(-8) => 8,
            Date.today().addYears(-8).addDays(-1) => 8
        };
        for (Date birthDate : expectedAges.keySet()) {
            Account child = new Account(
                Id = '001000000000001AAA',
                Name = 'Barn',
                INT_PersonIdent__c = '12345678910',
                CRM_Person__r = new Person__c(Name = '12345678910', INT_DateOfBirth__c = String.valueOf(birthDate))
            );
            stoPersonContext.PersonOption option = new stoPersonContext.PersonOption(child);

            Assert.areEqual('Barn (' + expectedAges.get(birthDate) + ' år)', option.label);
            Assert.areEqual(child.Id, option.value);
            Assert.areEqual(child.CRM_Person__r.Name, option.representedPersonIdentifier);
        }
    }

    @isTest
    static void personOptionWithoutBirthDateTest() {
        Account child = new Account(
            Id = '001000000000001AAA',
            Name = 'Barn',
            CRM_Person__r = new Person__c(Name = '12345678910')
        );
        stoPersonContext.PersonOption option = new stoPersonContext.PersonOption(child);

        Assert.areEqual('Barn', option.label);
        Assert.areEqual(child.Id, option.value);
        Assert.areEqual(child.CRM_Person__r.Name, option.representedPersonIdentifier);
    }

    @isTest
    static void personOptionUsesPersonIdentifierInsteadOfAccountCopyTest() {
        Account child = new Account(
            Id = '001000000000001AAA',
            Name = 'Barn',
            INT_PersonIdent__c = '12345678999',
            CRM_Person__r = new Person__c(Name = '12345678910')
        );
        stoPersonContext.PersonOption option = new stoPersonContext.PersonOption(child);

        Assert.areEqual('12345678910', option.representedPersonIdentifier);
    }

    private static Set<Id> inboxRecordIds(Map<String, Object> inbox) {
        Set<Id> ids = new Set<Id>();
        for (String key : new List<String>{ 'recent', 'older' }) {
            for (Object item : (List<Object>) inbox.get(key)) {
                Map<String, Object> card = (Map<String, Object>) JSON.deserializeUntyped(JSON.serialize(item));
                ids.add((Id) card.get('recordId'));
            }
        }
        return ids;
    }

    @isTest
    static void emptyInboxForSelfAndAuthorizedChildTest() {
        User viewer = parent();
        Id childId = account(UNSHARED_CHILD_IDENT).Id;
        FamilyMock mock = new FamilyMock(new List<String>{ UNSHARED_CHILD_IDENT }, true);
        mock.verification.childIdentifier = UNSHARED_CHILD_IDENT;
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        System.runAs(viewer) {
            Map<String, Object> ownInbox = inboxHelper.getAccessibleInbox(null);
            Assert.areEqual(0, ((List<Object>) ownInbox.get('recent')).size());
            Assert.areEqual(0, ((List<Object>) ownInbox.get('older')).size());
            Assert.areEqual(0, Limits.getCallouts(), 'Self lookup must not call the family service');
            Map<String, Object> childInbox = inboxHelper.getAccessibleInbox(childId);
            Assert.areEqual(0, ((List<Object>) childInbox.get('recent')).size());
            Assert.areEqual(0, ((List<Object>) childInbox.get('older')).size());
        }
        Assert.areEqual(1, mock.listing.calls);
        Assert.areEqual(1, mock.verification.calls);
        Test.stopTest();
    }

    @isTest
    static void inboxShowsVerifiedChildRecordsWithoutRecordSharingTest() {
        User viewer = parent();
        Account child = account(UNSHARED_CHILD_IDENT);
        Thread__c thread = lookupThread(child, 'Familie', 'STO', false);
        insert new Message__c(
            CRM_Thread__c = thread.Id,
            CRM_Message_Text__c = 'Child started this hidden conversation',
            CRM_From_Contact__c = child.PersonContactId,
            CRM_Type__c = 'Message'
        );
        Conversation_Note__c note = new Conversation_Note__c(
            CRM_Account__c = child.Id,
            CRM_Is_Read__c = false,
            CRM_Created_By_Ident__c = 'A123456',
            CRM_Conversation_Note__c = 'Samtalereferat for barnet'
        );
        insert as system note;
        FamilyMock mock = new FamilyMock(new List<String>{ UNSHARED_CHILD_IDENT }, true);
        mock.verification.childIdentifier = UNSHARED_CHILD_IDENT;
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        System.runAs(viewer) {
            Assert.areEqual(0, [SELECT COUNT() FROM Thread__c WHERE Id = :thread.Id]);
            Map<String, Object> inbox = inboxHelper.getAccessibleInbox(child.Id);
            Assert.areEqual(new Set<Id>{ thread.Id, note.Id }, inboxRecordIds(inbox));
            Assert.areEqual(2, ((List<Object>) inbox.get('recent')).size(), 'Open thread and unread note are recent');
            for (Object item : (List<Object>) inbox.get('recent')) {
                Map<String, Object> card = (Map<String, Object>) item;
                if ((Id) card.get('recordId') == thread.Id) {
                    Assert.areEqual(child.Name + ' startet samtalen', card.get('inboxSenderLabel'));
                }
            }
        }
        Assert.areEqual(1, mock.listing.calls);
        Assert.areEqual(1, mock.verification.calls);
        Test.stopTest();
    }

    @isTest
    static void inboxRejectsAccountNotReturnedByServiceTest() {
        User viewer = parent();
        Account child = account(UNRETURNED_CHILD_IDENT);
        lookupThread(child, 'Familie', 'STO', true);
        Test.setMock(HttpCalloutMock.class, new BarnMock(200, barnBody(new List<String>{ FIRST_CHILD_IDENT })));
        Test.startTest();
        System.runAs(viewer) {
            try {
                inboxHelper.getAccessibleInbox(child.Id);
                Assert.fail('Only children confirmed by nks-foreldreansvar may be read');
            } catch (AuraHandledException error) {
                Assert.areEqual('Du har ikke tilgang til samtalene for denne personen.', error.getMessage());
            }
        }
        Test.stopTest();
    }

    @isTest
    static void ownInboxFollowsRecordSharingTest() {
        User viewer = parent();
        Account self = account(PARENT_IDENT);
        // Owned by the test runner, so only org sharing can make it visible to the parent.
        Thread__c hiddenThread = lookupThread(self, 'Familie', 'STO', true);
        System.runAs(viewer) {
            lookupThread(self, 'Familie', 'STO', true);
            lookupThread(self, 'Familie', 'STO', true);
            Set<Id> visibleIds = new Map<Id, Thread__c>([SELECT Id FROM Thread__c WHERE CRM_Account__c = :self.Id])
                .keySet();
            Assert.isFalse(visibleIds.contains(hiddenThread.Id));
            Test.startTest();
            Map<String, Object> inbox = inboxHelper.getAccessibleInbox(null);
            Assert.areEqual(
                visibleIds,
                inboxRecordIds(inbox),
                'The own inbox shows exactly what record sharing allows'
            );
            Assert.areEqual(0, Limits.getCallouts(), 'The own inbox must not call the family service');
        }
        insert new Thread__Share(ParentId = hiddenThread.Id, UserOrGroupId = viewer.Id, AccessLevel = 'Read');
        System.runAs(viewer) {
            Map<String, Object> inbox = inboxHelper.getAccessibleInbox(null);
            Assert.isTrue(inboxRecordIds(inbox).contains(hiddenThread.Id), 'A Read share makes the thread visible');
            for (Object item : (List<Object>) inbox.get('recent')) {
                Map<String, Object> card = (Map<String, Object>) item;
                if ((Id) card.get('recordId') == hiddenThread.Id) {
                    Assert.areEqual('Familie', card.get('category'));
                    Assert.areEqual(
                        'Open thread lookup test',
                        ((Map<String, Object>) card.get('latestmessage')).get('messageText')
                    );
                }
            }
            Assert.areEqual(0, Limits.getCallouts(), 'Shared self threads must not call the family service');
        }
        Test.stopTest();
    }
}
