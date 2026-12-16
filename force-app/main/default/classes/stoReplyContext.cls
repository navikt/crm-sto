public with sharing class stoReplyContext {
    public static final String READ_ONLY_MESSAGE = 'Bare den personen som har startet samtalen kan svare eller avslutte samtalen.';

    @AuraEnabled
    public Boolean canReply;
    @AuraEnabled
    public String senderName;
    @AuraEnabled
    public String representedName;
    @AuraEnabled
    public String representedLabel;
    @AuraEnabled
    public String inboxSenderLabel;
    @AuraEnabled
    public Boolean isWritingForChild;
    @AuraEnabled
    public Boolean wasStartedOnBehalfOfOwner;

    @AuraEnabled(cacheable=true)
    public static stoReplyContext getReplyContext(Id threadId) {
        throw unavailable();
    }

    public static stoReplyContext fromThread(Thread__c thread) {
        throw unavailable();
    }

    @AuraEnabled(cacheable=true)
    public static String getReplyRecipientFirstName(Id threadId) {
        throw unavailable();
    }

    public static Map<Id, String> inboxSenderLabels(Set<Id> threadIds) {
        throw unavailable();
    }

    public static Map<Id, String> inboxSenderLabelsFromContexts(List<Thread__c> threads) {
        throw unavailable();
    }

    public static void checkMessages(List<Message__c> messages) {
        throw unavailable();
    }

    public static void checkClosures(List<Thread__c> changed, Map<Id, SObject> previous) {
        throw unavailable();
    }

    public static String senderLabel(Id viewerContactId, Message__c firstMessage) {
        throw unavailable();
    }

    private static AuraHandledException unavailable() {
        return new AuraHandledException('The feature-branch reply context is unavailable during the SIT2 rollback.');
    }

    public inherited sharing class ThreadContexts {
        public List<Thread__c> find(Set<Id> threadIds) {
            throw unavailable();
        }
    }
}
