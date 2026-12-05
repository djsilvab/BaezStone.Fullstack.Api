import { HttpClient } from '@angular/common/http';
import { Injectable } from '@angular/core';
import { Observable } from 'rxjs';
import { ClienteInterface } from './interfaces/ClienteInterface';
import { ResponseInterface } from './interfaces/ResponseInterface';
import { map } from 'rxjs/operators';

@Injectable({
  providedIn: 'root',
})
export class ClienteService {
  baseUrl: string = 'https://localhost:7276/api/Clientes';

  constructor(private http: HttpClient) {}

  getClientes(): Observable<ClienteInterface[]> {
    return this.http
      .get<ResponseInterface<ClienteInterface[]>>(this.baseUrl)
      .pipe(map((response) => response.result));
  }
}
