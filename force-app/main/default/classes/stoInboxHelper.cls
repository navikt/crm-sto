public with sharing class stoInboxHelper {
    private static Id accountId {
        get {
            return stoPersonContext.currentUser().AccountId;
        }
    }

    @AuraEnabled
    public static Map<String, Object> getAccessibleInbox(Id representedAccountId) {
        // Throws unless the account is the viewer's own or a child confirmed by nks-foreldreansvar.
        Id selectedAccountId = stoPersonContext.resolveAccountId(representedAccountId);
        User viewer = stoPersonContext.currentUser();
        InboxQuery query = new InboxQuery(selectedAccountId);
        if (selectedAccountId == viewer.AccountId) {
            return query.inbox();
        }
        return new RepresentedInbox().inbox(query);
    }

    // A parent with confirmed parental responsibility sees everything on the child's account, so the child's
    // inbox bypasses record sharing. Only use after the account has been authorized through stoPersonContext.
    private without sharing class RepresentedInbox {
        public Map<String, Object> inbox(InboxQuery query) {
            return query.inbox();
        }
    }

    // Record sharing follows the caller: with sharing for the viewer's own inbox, without for a represented child.
    private inherited sharing class InboxQuery {
        private final Id accountId;

        public InboxQuery(Id accountId) {
            this.accountId = accountId;
        }

        public Map<String, Object> inbox() {
            List<Object> recent = new List<Object>();
            List<Object> older = new List<Object>();
            List<Thread__c> threads = [
                SELECT
                    Id,
                    LastModifiedDate,
                    CRM_Number_of_unread_Messages__c,
                    CRM_Latest_Message_Datetime__c,
                    CRM_Closed_Date__c,
                    STO_ExternalName__c,
                    CRM_Is_Closed__c,
                    CRM_Thread_Type__c,
                    CRM_Related_Object__c,
                    Name,
                    NKS_Inbox_Title__c,
                    NKS_Inbox_Theme__c,
                    CRM_Theme_Group_Name__c,
                    STO_Category__c,
                    (
                        SELECT Id, CRM_Message_Text__c, CRM_External_Message__c
                        FROM Messages__r
                        WHERE CRM_Type__c = 'Message' OR CRM_Type__c = 'Info'
                        ORDER BY CRM_Sent_Datetime_Formula__c DESC
                        LIMIT 1
                    )
                FROM Thread__c
                WHERE CRM_Account__c = :accountId AND CRM_Thread_Type__c IN ('STO', 'BTO', 'STB', 'CHAT')
                ORDER BY CRM_Latest_Message_Datetime__c DESC
            ];
            Map<Id, String> senderLabels = senderLabels(new Map<Id, Thread__c>(threads).keySet());
            for (Thread__c record : threads) {
                Thread formatted = formatThread(record);
                if (formatted == null) {
                    continue;
                }
                formatted.inboxSenderLabel = senderLabels.get(record.Id);
                Map<String, Object> item = (Map<String, Object>) JSON.deserializeUntyped(JSON.serialize(formatted));
                item.put(
                    'category',
                    record.CRM_Thread_Type__c == 'CHAT' ? record.CRM_Theme_Group_Name__c : record.STO_Category__c
                );
                if (!record.CRM_Is_Closed__c || record.CRM_Number_of_unread_Messages__c > 0) {
                    recent.add(item);
                } else {
                    older.add(item);
                }
            }
            for (Conversation_Note__c record : [
                SELECT
                    Id,
                    LastModifiedDate,
                    CRM_Date_Time_Registered__c,
                    STO_External_Name__c,
                    CRM_Conversation_Note__c,
                    Name,
                    CRM_Is_Read__c,
                    CRM_Theme_Group_Name__c
                FROM Conversation_Note__c
                WHERE CRM_Account__c = :accountId AND CRM_Created_By_Ident__c != NULL
                ORDER BY CRM_Date_Time_Registered__c DESC
            ]) {
                Map<String, Object> item = (Map<String, Object>) JSON.deserializeUntyped(
                    JSON.serialize(formatConversationNote(record, record.CRM_Is_Read__c))
                );
                item.put('category', record.CRM_Theme_Group_Name__c);
                if (record.CRM_Is_Read__c) {
                    older.add(item);
                } else {
                    recent.add(item);
                }
            }
            return new Map<String, Object>{ 'recent' => recent, 'older' => older };
        }

        private Map<Id, String> senderLabels(Set<Id> threadIds) {
            return stoReplyContext.inboxSenderLabelsFromContexts(new stoReplyContext.ThreadContexts().find(threadIds));
        }
    }

    @AuraEnabled
    public static List<thread> getAccessibleOpenThreadsForPerson(
        String category,
        String threadType,
        Id representedAccountId
    ) {
        String validCategory = STO_ThreadPolicy.validateCategory(category);
        STO_ThreadPolicy.getThreadTypes(threadType);
        Id selectedAccountId = stoPersonContext.resolveAccountId(representedAccountId);
        return getAuthorizedOpenThreads(validCategory, threadType, selectedAccountId);
    }

    public static List<thread> getOpenThreadsForPerson(
        String category,
        String threadType,
        String representedPersonIdentifier
    ) {
        String validCategory = STO_ThreadPolicy.validateCategory(category);
        STO_ThreadPolicy.getThreadTypes(threadType);
        stoPersonContext.AccountIdentity identity = stoPersonContext.resolveThreadAccountIdentity(
            representedPersonIdentifier
        );
        return getAuthorizedOpenThreads(validCategory, threadType, identity.accountId);
    }

    private static List<thread> getAuthorizedOpenThreads(String category, String threadType, Id selectedAccountId) {
        if (selectedAccountId == stoPersonContext.getCurrentUserAccountIdentity().accountId) {
            return getOpenThreadsForAccount(category, threadType, selectedAccountId);
        }
        return new RepresentedOpenThreads().find(category, threadType, selectedAccountId);
    }

    public static List<thread> getOpenThreadsForAccount(String category, String threadType, Id selectedAccountId) {
        return new OpenThreads().find(category, threadType, selectedAccountId);
    }

    private without sharing class RepresentedOpenThreads {
        public List<thread> find(String category, String threadType, Id selectedAccountId) {
            return new OpenThreads().find(category, threadType, selectedAccountId);
        }
    }

    private inherited sharing class OpenThreads {
        public List<thread> find(String category, String threadType, Id selectedAccountId) {
            String validCategory = STO_ThreadPolicy.validateCategory(category);
            List<String> allowedTypes = STO_ThreadPolicy.getThreadTypes(threadType);
            List<Thread__c> openThreads = [
                SELECT
                    Id,
                    LastModifiedDate,
                    CRM_Number_of_unread_Messages__c,
                    CRM_Latest_Message_Datetime__c,
                    CRM_Closed_Date__c,
                    STO_ExternalName__c,
                    CRM_Is_Closed__c,
                    CRM_Thread_Type__c,
                    CRM_Related_Object__c,
                    Name,
                    NKS_Inbox_Title__c,
                    NKS_Inbox_Theme__c,
                    (
                        SELECT Id, CRM_Message_Text__c, CRM_External_Message__c
                        FROM Messages__r
                        WHERE CRM_Type__c = 'Message' OR CRM_Type__c = 'Info'
                        ORDER BY CRM_Sent_Datetime_Formula__c DESC, Id DESC
                        LIMIT 1
                    )
                FROM Thread__c
                WHERE
                    CRM_Is_Closed__c = FALSE
                    AND CRM_Thread_Type__c IN :allowedTypes
                    AND STO_Category__c = :validCategory
                    AND CRM_Account__c = :selectedAccountId
                ORDER BY CRM_Latest_Message_Datetime__c DESC, Id DESC
            ];
            List<Thread__c> contexts = new stoReplyContext.ThreadContexts()
                .find(new Map<Id, Thread__c>(openThreads).keySet());
            Map<Id, String> senderLabels = stoReplyContext.inboxSenderLabelsFromContexts(contexts);
            List<thread> result = new List<thread>();
            for (Thread__c record : openThreads) {
                thread item = formatThread(record);
                if (item != null) {
                    item.inboxSenderLabel = senderLabels.get(record.Id);
                    result.add(item);
                }
            }
            return result;
        }
    }

    @AuraEnabled(cacheable=true)
    public static List<thread> getThreads() {
        List<thread> inboxlist = new List<thread>();
        List<Thread__c> threadList = [
            SELECT
                Id,
                LastModifiedDate,
                CRM_Number_of_unread_Messages__c,
                CRM_Latest_Message_Datetime__c,
                CRM_Closed_Date__c,
                STO_ExternalName__c,
                CRM_Is_Closed__c,
                CRM_Thread_Type__c,
                CRM_Related_Object__c,
                Name,
                NKS_Inbox_Title__c,
                NKS_Inbox_Theme__c,
                (
                    SELECT Id, CRM_Message_Text__c, CRM_External_Message__c
                    FROM Messages__r
                    WHERE CRM_Type__c = 'Message' OR CRM_Type__c = 'Info'
                    ORDER BY CRM_Sent_Datetime_Formula__c DESC
                    LIMIT 1
                )
            FROM Thread__c
            WHERE
                CRM_Number_of_unread_Messages__c = 0
                AND CRM_Is_Closed__C = TRUE
                AND CRM_Thread_Type__c IN ('STO', 'BTO', 'STB', 'CHAT')
                AND CRM_Account__c = :accountId
            ORDER BY CRM_Latest_Message_Datetime__c DESC
        ];
        Map<Id, String> senderLabels = stoReplyContext.inboxSenderLabels(new Map<Id, Thread__c>(threadList).keySet());
        for (Thread__c t : threadList) {
            thread item = formatThread(t);
            if (item != null) {
                item.inboxSenderLabel = senderLabels.get(t.Id);
            }
            inboxlist.add(item);
        }
        List<Conversation_Note__c> noteList = [
            SELECT
                Id,
                LastModifiedDate,
                CRM_Date_Time_Registered__c,
                STO_External_Name__c,
                CRM_Conversation_Note__c,
                Name
            FROM Conversation_Note__c
            WHERE CRM_Is_Read__c = TRUE AND CRM_Created_By_Ident__c != NULL AND CRM_Account__c = :accountId
            ORDER BY CRM_Date_Time_Registered__c DESC
        ];
        for (Conversation_Note__c t : noteList) {
            inboxlist.add(formatConversationNote(t, true));
        }
        return inboxlist;
    }

    @AuraEnabled(cacheable=true)
    public static List<thread> getRecentThreads() {
        List<thread> inboxlist = new List<thread>();
        List<Thread__c> threadList = [
            SELECT
                Id,
                LastModifiedDate,
                CRM_Number_of_unread_Messages__c,
                CRM_Latest_Message_Datetime__c,
                CRM_Closed_Date__c,
                STO_ExternalName__c,
                CRM_Is_Closed__c,
                CRM_Thread_Type__c,
                CRM_Related_Object__c,
                Name,
                NKS_Inbox_Title__c,
                NKS_Inbox_Theme__c,
                (
                    SELECT Id, CRM_Message_Text__c, CRM_External_Message__c
                    FROM Messages__r
                    WHERE CRM_Type__c = 'Message' OR CRM_Type__c = 'Info'
                    ORDER BY CRM_Sent_Datetime_Formula__c DESC
                    LIMIT 1
                )
            FROM Thread__c
            WHERE
                (CRM_Number_of_unread_Messages__c > 0
                OR CRM_Is_Closed__c = FALSE)
                AND CRM_Thread_Type__c IN ('STO', 'BTO', 'STB', 'CHAT')
                AND CRM_Account__c = :accountId
            ORDER BY CRM_Latest_Message_Datetime__c DESC
        ];
        Map<Id, String> senderLabels = stoReplyContext.inboxSenderLabels(new Map<Id, Thread__c>(threadList).keySet());
        for (Thread__c t : threadList) {
            thread item = formatThread(t);
            if (item != null) {
                item.inboxSenderLabel = senderLabels.get(t.Id);
            }
            inboxlist.add(item);
        }
        List<Conversation_Note__c> noteList = [
            SELECT
                Id,
                LastModifiedDate,
                CRM_Date_Time_Registered__c,
                STO_External_Name__c,
                CRM_Conversation_Note__c,
                Name
            FROM Conversation_Note__c
            WHERE CRM_Is_Read__c = FALSE AND CRM_Created_By_Ident__c != NULL AND CRM_Account__c = :accountId
            ORDER BY CRM_Date_Time_Registered__c DESC
        ];
        for (Conversation_Note__c t : noteList) {
            inboxlist.add(formatConversationNote(t, false));
        }
        return inboxlist;
    }

    public static Thread formatThread(Thread__c t) {
        if (t.Messages__r != null && t.Messages__r.size() > 0) {
            Thread thread = new Thread();
            Message message = new Message();
            thread.name = t.STO_ExternalName__c;
            thread.recordId = t.CRM_Thread_Type__c == 'CHAT' ? t.CRM_Related_Object__c : t.Id;
            thread.lastModifiedDate = t.LastModifiedDate;
            thread.closeDate = t.CRM_Closed_Date__c;
            thread.numberOfUnreadMessages = t.CRM_Number_of_unread_Messages__c;
            thread.latestMessageDate = t.CRM_Latest_Message_Datetime__c;
            thread.objectName = t.CRM_Thread_Type__c == 'CHAT'
                ? 'chat'
                : (t.CRM_Thread_Type__c == 'BTO' ? 'beskjed-til-oss' : 'skriv-til-oss');
            thread.status = (t.CRM_Is_Closed__c) ? 'Avsluttet' : 'Åpen';
            thread.recordName = t.Name;
            message.recordId = t.Messages__r[0]?.Id;
            message.messageText = t.Messages__r[0]
                ?.CRM_Message_Text__c
                ?.left(500)
                ?.replaceAll('<[^>]+>', ' ')
                .replaceAll('(\\r|\\n)+', ' ');
            message.isExternal = t.Messages__r[0]?.CRM_External_Message__c;
            thread.latestmessage = message;
            thread.inboxTitle = t.NKS_Inbox_Title__c;
            thread.inboxTheme = t.NKS_Inbox_Theme__c;
            return thread;
        }
        return null;
    }

    public static thread formatConversationNote(Conversation_Note__c t, Boolean read) {
        thread i = new thread();
        message m = new message();
        i.name = t.STO_External_Name__c;
        i.recordId = t.Id;
        i.lastModifiedDate = t.LastModifiedDate;
        i.closeDate = t.CRM_Date_Time_Registered__c;
        i.numberOfUnreadMessages = read ? 0 : 1;
        i.latestMessageDate = t.CRM_Date_Time_Registered__c;
        i.objectName = 'samtalereferat';
        i.status = 'Avsluttet';
        i.recordName = t.Name;
        m.messageText = t.CRM_Conversation_Note__c?.replaceAll('<[^>]+>', ' ').replaceAll('(\\r|\\n)+', ' ');
        m.recordId = t.Id;
        i.latestmessage = m;
        return i;
    }

    public class Thread {
        @AuraEnabled
        public Id recordId;
        @AuraEnabled
        public String name;
        @AuraEnabled
        public Datetime lastModifiedDate;
        @AuraEnabled
        public Datetime closeDate;
        @AuraEnabled
        public Decimal numberOfUnreadMessages;
        @AuraEnabled
        public Datetime latestMessageDate;
        @AuraEnabled
        public String objectName;
        @AuraEnabled
        public String status;
        @AuraEnabled
        public message latestmessage;
        @AuraEnabled
        public String recordName;
        @AuraEnabled
        public String inboxTitle;
        @AuraEnabled
        public String inboxTheme;
        @AuraEnabled
        public String inboxSenderLabel;
    }

    public class Message {
        @AuraEnabled
        public Id recordId;
        @AuraEnabled
        public String messageText;
        @Auraenabled
        public Boolean isExternal;
    }

    @AuraEnabled
    public static void markAsRead(Id conversationNoteId) {
        List<Conversation_Note__c> noteList = [
            SELECT Id
            FROM Conversation_Note__c
            WHERE CRM_Is_Read__c = FALSE AND Id = :conversationNoteId
            LIMIT 1
        ];
        for (Conversation_Note__c cn : noteList) {
            cn.CRM_Is_Read__c = true;
            cn.CRM_Read_Date__c = DateTime.now();
        }
        update noteList;
    }
}
