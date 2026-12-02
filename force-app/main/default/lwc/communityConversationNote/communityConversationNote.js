import { LightningElement, api } from 'lwc';
import getNoteView from '@salesforce/apex/stoConversationNoteView.getNoteView';
import markAsRead from '@salesforce/apex/stoInboxHelper.markAsRead';
import { setDecoratorParams } from 'c/inboxAmplitude';

export default class CommunityConversationNote extends LightningElement {
    @api title;

    name;
    note;
    date;
    relatedNotes;
    themeGroup;
    loadError;
    _recordId;
    latestRequestId = 0;

    @api
    get recordId() {
        return this._recordId;
    }
    set recordId(value) {
        if (value === this._recordId) return;
        this._recordId = value;
        this.loadNote();
    }

    async loadNote() {
        const requestId = ++this.latestRequestId;
        const recordId = this.recordId;
        this.name = undefined;
        this.note = undefined;
        this.date = undefined;
        this.themeGroup = undefined;
        this.relatedNotes = undefined;
        this.loadError = undefined;
        if (!recordId) return;

        try {
            const data = await getNoteView({ recordId });
            if (requestId !== this.latestRequestId) return;
            this.name = data.note.Name;
            this.note = data.note.CRM_Conversation_Note__c;
            this.date = data.note.CRM_Registered_Datetime_Formula__c;
            this.themeGroup = data.note.CRM_Theme_Group_Name__c;
            this.relatedNotes = data.relatedNotes;
            setDecoratorParams('Samtalereferat', 'Samtalereferat', this.themeGroup);
            if (data.isOwnNote === true) {
                markAsRead({ conversationNoteId: recordId }).catch((error) => {
                    console.error('Could not mark conversation note as read:', error);
                });
            }
        } catch (error) {
            if (requestId !== this.latestRequestId) return;
            this.loadError = 'Vi kunne ikke hente samtalereferatet. Oppdater siden og prøv på nytt.';
            console.error('Error getting conversation note:', error);
        }
    }

    get showRelatedNotes() {
        return this.relatedNotes && this.relatedNotes.length > 0;
    }
}
