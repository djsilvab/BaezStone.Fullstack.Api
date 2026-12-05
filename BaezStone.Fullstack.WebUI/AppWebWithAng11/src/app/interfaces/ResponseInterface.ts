export interface ResponseInterface<T> { 
    isSuccess: boolean;
    result: T;
    displayMessage: string;
    errorMessages: Array<string>;
}