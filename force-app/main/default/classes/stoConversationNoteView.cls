public with sharing class stoConversationNoteView {
    @AuraEnabled
    public static ViewData getNoteView(String recordId) {
        Id noteId = validatedId(recordId);
        Id viewerAccountId = stoPersonContext.currentUser().AccountId;
        if (viewerAccountId != null) {
            NoteReader reader = new NoteReader();
            Conversation_Note__c ownNote = reader.find(noteId, viewerAccountId);
            if (ownNote != null) {
                authorizeAccount(viewerAccountId);
                ViewData ownView = reader.toViewData(ownNote, viewerAccountId);
                ownView.isOwnNote = true;
                return ownView;
            }
        }
        Id accountId = authorizeAccount(new RepresentedNoteReader().ownerAccountId(noteId));
        ViewData result = isRepresented(accountId)
            ? new RepresentedNoteReader().read(noteId, accountId)
            : new NoteReader().read(noteId, accountId);
        result.isOwnNote = viewerAccountId != null && viewerAccountId == accountId;
        return result;
    }

    private static Boolean isRepresented(Id accountId) {
        User viewer = stoPersonContext.currentUser();
        return viewer.IsPortalEnabled && accountId != viewer.AccountId;
    }

    private static Id validatedId(String recordId) {
        if (String.isBlank(recordId)) {
            throw stoHelperClass.handledError('A valid conversation note ID is required.');
        }
        Id noteId;
        try {
            noteId = Id.valueOf(recordId);
        } catch (StringException error) {
            throw stoHelperClass.handledError('A valid conversation note ID is required.');
        }
        if (noteId == null || noteId.getSObjectType() != Conversation_Note__c.SObjectType) {
            throw stoHelperClass.handledError('A valid conversation note ID is required.');
        }
        return noteId;
    }

    private static Id authorizeAccount(Id accountId) {
        User viewer = stoPersonContext.currentUser();
        if (!viewer.IsPortalEnabled && viewer.UserType != 'Guest') {
            return accountId;
        }
        if (accountId == null) {
            throw unavailable();
        }
        try {
            stoPersonContext.resolveAccountId(accountId);
        } catch (AuraHandledException error) {
            throw unavailable();
        } catch (stoHelperClass.NoParentalResponsibilityException error) {
            throw unavailable();
        } catch (stoHelperClass.ChildAccountNotFoundException error) {
            throw unavailable();
        }
        return accountId;
    }

    private static AuraHandledException unavailable() {
        return stoHelperClass.handledError('Conversation note not found or unavailable.');
    }

    public class ViewData {
        @AuraEnabled
        public Conversation_Note__c note;
        @AuraEnabled
        public List<Conversation_Note__c> relatedNotes;
        @AuraEnabled
        public Boolean isOwnNote;
    }

    private without sharing class RepresentedNoteReader {
        public Id ownerAccountId(Id noteId) {
            List<Conversation_Note__c> notes = [
                SELECT CRM_Account__c
                FROM Conversation_Note__c
                WHERE Id = :noteId
                WITH SYSTEM_MODE
            ];
            return notes.isEmpty() ? null : notes[0].CRM_Account__c;
        }

        public ViewData read(Id noteId, Id accountId) {
            return new NoteReader().read(noteId, accountId);
        }
    }

    private inherited sharing class NoteReader {
        public ViewData read(Id noteId, Id accountId) {
            Conversation_Note__c note = find(noteId, accountId);
            if (note == null) {
                throw unavailable();
            }
            return toViewData(note, accountId);
        }

        public Conversation_Note__c find(Id noteId, Id accountId) {
            List<Conversation_Note__c> notes = [
                SELECT
                    Id,
                    Name,
                    CRM_Conversation_Note__c,
                    CRM_Registered_Datetime_Formula__c,
                    CRM_Theme_Group_Name__c,
                    CRM_Henvendelse_BehandlingskjedeId__c,
                    CRM_Henvendelse_BehandlingsId__c,
                    CRM_API_Reference__c
                FROM Conversation_Note__c
                WHERE Id = :noteId AND CRM_Account__c = :accountId
                WITH SYSTEM_MODE
            ];
            return notes.isEmpty() ? null : notes[0];
        }

        public ViewData toViewData(Conversation_Note__c note, Id accountId) {
            ViewData result = new ViewData();
            result.note = note;
            result.relatedNotes = new relatedConversationNoteHelper.RelatedNotes()
                .find(
                    result.note.CRM_Henvendelse_BehandlingskjedeId__c,
                    result.note.CRM_Henvendelse_BehandlingsId__c,
                    result.note.CRM_API_Reference__c,
                    new Set<Id>{ accountId }
                );
            return result;
        }
    }
}
