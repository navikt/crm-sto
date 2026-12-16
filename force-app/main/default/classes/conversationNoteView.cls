public with sharing class conversationNoteView {
    @AuraEnabled
    public static ViewData getNoteView(String recordId) {
        throw new AuraHandledException('Conversation note view is unavailable during the SIT2 rollback.');
    }

    public class ViewData {
        @AuraEnabled
        public Conversation_Note__c note;
        @AuraEnabled
        public List<Conversation_Note__c> relatedNotes;
        @AuraEnabled
        public Boolean isOwnNote;
    }
}
