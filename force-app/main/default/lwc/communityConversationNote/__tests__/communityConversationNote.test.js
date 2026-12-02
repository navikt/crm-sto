import { createElement } from 'lwc';
import { setImmediate } from 'timers';
import CommunityConversationNote from 'c/communityConversationNote';
import getNoteView from '@salesforce/apex/stoConversationNoteView.getNoteView';
import markAsRead from '@salesforce/apex/stoInboxHelper.markAsRead';
import { setDecoratorParams } from 'c/inboxAmplitude';

jest.mock('@salesforce/apex/stoConversationNoteView.getNoteView', () => ({ default: jest.fn() }), { virtual: true });
jest.mock('@salesforce/apex/stoInboxHelper.markAsRead', () => ({ default: jest.fn() }), { virtual: true });
jest.mock('c/inboxAmplitude', () => ({ setDecoratorParams: jest.fn() }), { virtual: true });

const flushPromises = () => new Promise((resolve) => setImmediate(resolve));
const view = (id, isOwnNote = false) => ({
    isOwnNote,
    note: {
        Id: id,
        Name: id,
        CRM_Conversation_Note__c: `Note for ${id}`,
        CRM_Registered_Datetime_Formula__c: '2026-12-01T10:00:00.000Z',
        CRM_Theme_Group_Name__c: 'Familie'
    },
    relatedNotes: [
        { Id: 'related-first', CRM_Date_Time_Registered__c: '2026-11-30T10:00:00.000Z' },
        { Id: 'related-second', CRM_Date_Time_Registered__c: '2026-11-29T10:00:00.000Z' }
    ]
});

function render(recordId) {
    const element = createElement('c-community-conversation-note', { is: CommunityConversationNote });
    element.recordId = recordId;
    document.body.appendChild(element);
    return element;
}

describe('authorized conversation note viewing', () => {
    beforeEach(() => {
        markAsRead.mockResolvedValue();
    });

    afterEach(() => {
        while (document.body.firstChild) {
            document.body.removeChild(document.body.firstChild);
        }
        jest.resetAllMocks();
        jest.restoreAllMocks();
    });

    it('renders authorized child note data and related notes without marking it as read', async () => {
        let resolve;
        getNoteView.mockReturnValue(new Promise((done) => (resolve = done)));
        const element = render('child-note');
        expect(markAsRead).not.toHaveBeenCalled();
        resolve(view('child-note'));
        await flushPromises();
        expect(getNoteView).toHaveBeenCalledWith({ recordId: 'child-note' });
        expect(element.shadowRoot.querySelector('lightning-formatted-rich-text').value).toBe('Note for child-note');
        expect(element.shadowRoot.querySelector('c-crm-nav-formatted-date').date).toBe(
            view('child-note').note.CRM_Registered_Datetime_Formula__c
        );
        expect(
            [...element.shadowRoot.querySelectorAll('c-community-conversation-note-related-item')].map(
                (item) => item.note
            )
        ).toEqual(view('child-note').relatedNotes);
        expect(markAsRead).not.toHaveBeenCalled();
        expect(setDecoratorParams).toHaveBeenCalledWith('Samtalereferat', 'Samtalereferat', 'Familie');
    });

    it('clears previously loaded data and shows an error when access is denied', async () => {
        jest.spyOn(console, 'error').mockImplementation(() => {});
        getNoteView.mockResolvedValueOnce(view('own-note', true)).mockRejectedValueOnce(new Error('Access denied'));
        const element = render('own-note');
        await flushPromises();
        element.recordId = 'unrelated-note';
        await flushPromises();
        expect(element.shadowRoot.querySelector('lightning-formatted-rich-text')).toBeNull();
        expect(element.shadowRoot.querySelector('c-community-conversation-note-related-item')).toBeNull();
        expect(element.shadowRoot.querySelector('.load-error').textContent).toContain(
            'Vi kunne ikke hente samtalereferatet.'
        );
        expect(markAsRead).toHaveBeenCalledTimes(1);
    });

    it.each(['resolve', 'reject'])('ignores a stale %s after navigating to another note', async (outcome) => {
        let resolve;
        let reject;
        getNoteView.mockReturnValueOnce(
            new Promise((done, fail) => {
                resolve = done;
                reject = fail;
            })
        );
        getNoteView.mockResolvedValueOnce(view('second-note', true));
        const element = render('first-note');
        element.recordId = 'second-note';
        await flushPromises();
        if (outcome === 'resolve') {
            resolve(view('first-note'));
        } else {
            reject(new Error('Access denied'));
        }
        await flushPromises();
        expect(element.shadowRoot.querySelector('lightning-formatted-rich-text').value).toBe('Note for second-note');
        expect(element.shadowRoot.querySelector('.load-error')).toBeNull();
        expect(markAsRead).toHaveBeenCalledTimes(1);
        expect(markAsRead).toHaveBeenCalledWith({ conversationNoteId: 'second-note' });
    });

    it('invalidates an in-flight request when the record ID is cleared', async () => {
        let resolve;
        getNoteView.mockReturnValueOnce(new Promise((done) => (resolve = done)));
        const element = render('child-note');
        element.recordId = undefined;
        resolve(view('child-note'));
        await flushPromises();
        expect(element.shadowRoot.querySelector('lightning-formatted-rich-text').value).toBeUndefined();
        expect(markAsRead).not.toHaveBeenCalled();
    });

    it('keeps the note visible and logs read-flag failures', async () => {
        const error = new Error('Read update failed');
        const log = jest.spyOn(console, 'error').mockImplementation(() => {});
        getNoteView.mockResolvedValueOnce({ ...view('own-note', true), relatedNotes: [] });
        markAsRead.mockRejectedValueOnce(error);
        const element = render('own-note');
        await flushPromises();
        expect(element.shadowRoot.querySelector('lightning-formatted-rich-text').value).toBe('Note for own-note');
        expect(element.shadowRoot.querySelector('c-community-conversation-note-related-item')).toBeNull();
        expect(log).toHaveBeenCalledWith('Could not mark conversation note as read:', error);
    });

    it('marks only own notes when navigating to a child note', async () => {
        getNoteView.mockResolvedValueOnce(view('own-note', true)).mockResolvedValueOnce(view('child-note'));
        const element = render('own-note');
        await flushPromises();
        expect(markAsRead).toHaveBeenCalledWith({ conversationNoteId: 'own-note' });
        element.recordId = 'child-note';
        await flushPromises();
        expect(element.shadowRoot.querySelector('lightning-formatted-rich-text').value).toBe('Note for child-note');
        expect(markAsRead).toHaveBeenCalledTimes(1);
    });
});
