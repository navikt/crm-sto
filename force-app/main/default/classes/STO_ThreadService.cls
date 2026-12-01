public with sharing class STO_ThreadService {
    public static Thread__c createThread(stoHelperClass.ThreadData info) {
        validateInput(info);
        String threadType = STO_ThreadPolicy.creationType(info.type);
        String category = STO_ThreadPolicy.validateCategory(info.theme);
        String representedIdentifier = info.representedPersonIdentifier;
        if (representedIdentifier != null && String.isBlank(representedIdentifier)) {
            stoHelperClass.logError('Thread creation rejected: represented person identifier is blank.');
            throw new stoHelperClass.InvalidThreadDataException('A represented person identifier is required.');
        }
        if (representedIdentifier != null) {
            STO_ThreadPolicy.validateRepresentation(threadType, category, info.inboxTheme);
        }
        stoPersonContext.AccountIdentity threadAccountIdentity = stoPersonContext.resolveThreadAccountIdentity(
            representedIdentifier
        );
        Thread__c thread = toThread(info, threadAccountIdentity, threadType, category);

        STO_ThreadPolicy.lockAccount(threadAccountIdentity.accountId);
        if (
            STO_ThreadPolicy.countOpenThreads(threadAccountIdentity.accountId, category, threadType) >=
            STO_ThreadPolicy.maxThreadCount(threadType)
        ) {
            stoHelperClass.logError(
                'Thread creation rejected: maximum open thread count reached. Thread type: ' +
                    threadType +
                    ', limit: ' +
                    STO_ThreadPolicy.maxThreadCount(threadType) +
                    '.'
            );
            throw new stoHelperClass.MaxThreadLimitReachedException('Maximum open thread count reached.');
        }

        Message__c message = new Message__c(
            CRM_Message_Text__c = info.msgText,
            CRM_From_Contact__c = stoPersonContext.getCurrentUserAccountIdentity().contactId,
            CRM_Read__c = true,
            CRM_Read_Datetime__c = DateTime.now()
        );
        Savepoint savepoint = Database.setSavepoint();
        try {
            if (representedIdentifier == null) {
                new ThreadWriter().save(thread, message);
            } else {
                new RepresentedThreadWriter().save(thread, message);
            }
        } catch (DmlException e) {
            Database.rollback(savepoint);
            stoHelperClass.logError('Thread creation failed: ' + e.getDmlType(0));
            throw new stoHelperClass.ThreadOrMessageException('Unable to create the thread and its message.');
        }
        return thread;
    }

    // The parent usually has no share on the child's account, so a thread that looks up to it must be saved
    // without sharing. Only use after resolveThreadAccountIdentity has confirmed parental responsibility.
    private without sharing class RepresentedThreadWriter {
        public void save(Thread__c thread, Message__c message) {
            new ThreadWriter().save(thread, message);
        }
    }

    // Record sharing follows the caller: with sharing for the user's own thread, without for a represented child.
    private inherited sharing class ThreadWriter {
        public void save(Thread__c thread, Message__c message) {
            insert as system thread;
            message.CRM_Thread__c = thread.Id;
            insert as system message;
        }
    }

    private static void validateInput(stoHelperClass.ThreadData info) {
        if (info == null) {
            stoHelperClass.logError('Thread creation rejected: thread data is missing.');
            throw new stoHelperClass.InvalidThreadDataException('Thread data is required.');
        }
        if (String.isBlank(info.msgText) || info.msgText.length() > STO_ThreadPolicy.MAX_MESSAGE_LENGTH) {
            stoHelperClass.logError(
                'Thread creation rejected: message is blank or exceeds the length limit. Actual length: ' +
                    (info.msgText == null ? 0 : info.msgText.length()) +
                    ', maximum length: ' +
                    STO_ThreadPolicy.MAX_MESSAGE_LENGTH +
                    '.'
            );
            throw new stoHelperClass.InvalidThreadDataException('Received empty message or message is too long.');
        }
        if (info.medskriv == null) {
            stoHelperClass.logError('Thread creation rejected: training consent choice is missing.');
            throw new stoHelperClass.InvalidThreadDataException('Did not receive medskriv consent.');
        }
        Integer titleLength = info.inboxTitle == null ? 0 : info.inboxTitle.length();
        Integer themeLength = info.inboxTheme == null ? 0 : info.inboxTheme.length();
        Integer maxTitleLength = Thread__c.NKS_Inbox_Title__c.getDescribe().getLength();
        Integer maxThemeLength = Thread__c.NKS_Inbox_Theme__c.getDescribe().getLength();
        if (titleLength > maxTitleLength || themeLength > maxThemeLength) {
            stoHelperClass.logError(
                'Thread creation rejected: inbox title or theme exceeds the length limit. ' +
                    'inboxTitle length: ' +
                    titleLength +
                    ', maximum: ' +
                    maxTitleLength +
                    '; inboxTheme length: ' +
                    themeLength +
                    ', maximum: ' +
                    maxThemeLength +
                    '.'
            );
            throw new stoHelperClass.InvalidThreadDataException('Inbox title or theme is too long.');
        }
    }

    private static Thread__c toThread(
        stoHelperClass.ThreadData info,
        stoPersonContext.AccountIdentity accountIdentity,
        String threadType,
        String category
    ) {
        Schema.RecordTypeInfo recordType = Thread__c.SObjectType.getDescribe()
            .getRecordTypeInfosByDeveloperName()
            .get('NKS_Thread');
        if (recordType == null) {
            stoHelperClass.logError('NKS_Thread record type is missing.');
            throw new stoHelperClass.ThreadOrMessageException('Thread configuration is unavailable.');
        }
        return new Thread__c(
            CRM_Contact__c = accountIdentity.contactId,
            CRM_Account__c = accountIdentity.accountId,
            Name = threadType == 'BTO' ? 'Beskjed til oss' : 'Skriv til oss',
            CRM_Thread_Type__c = threadType,
            STO_Category__c = category,
            STO_Medskriv__c = info.medskriv,
            NKS_Inbox_Title__c = info.inboxTitle,
            NKS_Inbox_Theme__c = info.inboxTheme,
            NKS_Experience_Site_Source__c = info.disabilityCampaign == true ? 'Uforekampanje' : null,
            RecordTypeId = recordType.getRecordTypeId()
        );
    }
}
