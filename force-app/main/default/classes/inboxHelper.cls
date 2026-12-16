public with sharing class inboxHelper {
    @AuraEnabled
    public static Map<String, Object> getAccessibleInbox(Id representedAccountId) {
        throw unavailable();
    }

    @AuraEnabled
    public static List<Thread> getAccessibleOpenThreadsForPerson(
        String category,
        String threadType,
        Id representedAccountId
    ) {
        throw unavailable();
    }

    public static List<Thread> getOpenThreadsForPerson(
        String category,
        String threadType,
        String representedPersonIdentifier
    ) {
        throw unavailable();
    }

    public static List<Thread> getOpenThreadsForAccount(String category, String threadType, Id selectedAccountId) {
        throw unavailable();
    }

    @AuraEnabled(cacheable=true)
    public static List<Thread> getThreads() {
        throw unavailable();
    }

    @AuraEnabled(cacheable=true)
    public static List<Thread> getRecentThreads() {
        throw unavailable();
    }

    public static Thread formatThread(Thread__c t) {
        throw unavailable();
    }

    public static Thread formatConversationNote(Conversation_Note__c t, Boolean read) {
        throw unavailable();
    }

    @AuraEnabled
    public static void markAsRead(Id conversationNoteId) {
        throw unavailable();
    }

    private static AuraHandledException unavailable() {
        return new AuraHandledException('The feature-branch inbox is unavailable during the SIT2 rollback.');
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
        public Message latestmessage;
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
        @AuraEnabled
        public Boolean isExternal;
    }
}
