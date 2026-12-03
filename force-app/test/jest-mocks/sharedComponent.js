import { LightningElement, api } from 'lwc';
import template from './sharedComponent.html';

export default class SharedComponent extends LightningElement {
    @api options;
    @api value;
    @api date;
    @api size;
    @api showModal;
    @api modalHeader;
    @api header;
    @api content;
    @api desktopStyle;
    @api mobileStyle;
    @api centerButtons;
    @api noCancelButton;
    @api label;
    @api required;
    @api invalid;
    @api errorMessage;
    @api alertType;
    @api alertText;
    @api messageGroups;
    @api maxLength;
    @api description;
    @api labelText;
    @api errorList;
    @api clearText;

    render() {
        return template;
    }

    @api
    reportValidity() {
        return true;
    }

    @api
    getValue() {
        return this.value;
    }
}
