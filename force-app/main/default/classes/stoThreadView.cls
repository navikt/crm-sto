public with sharing class stoThreadView {
    @AuraEnabled
    public static ViewData getThreadView(String recordId) {
        throw unavailable();
    }

    @AuraEnabled
    public static void markAsRead(String recordId) {
        throw unavailable();
    }

    @AuraEnabled
    public static Boolean createThreadMessage(String recordId, String messageText) {
        throw unavailable();
    }

    private static AuraHandledException unavailable() {
        return new AuraHandledException('The feature-branch thread view is unavailable during the SIT2 rollback.');
    }

    public class ViewData {
        @AuraEnabled
        public Thread__c thread;
        @AuraEnabled
        public List<CRM_MessageHelperExperience.MessageGroupWrapper> messageGroups;
        @AuraEnabled
        public stoReplyContext replyContext;
    }
}
