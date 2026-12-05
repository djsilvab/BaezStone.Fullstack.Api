import { Component, OnInit } from '@angular/core';
import { ClienteService } from '../cliente.service';
import { MatTableDataSource } from '@angular/material/table';
import { ClienteInterface } from '../interfaces/ClienteInterface';

@Component({
  selector: 'app-clientes',
  templateUrl: './clientes.component.html',
  styleUrls: ['./clientes.component.scss']
})
export class ClientesComponent implements OnInit {

  dataSource = new MatTableDataSource<ClienteInterface>([]);
  displayedColumns : Array<string> = ['nombres', 'apellidos', 'direccion'];

  constructor(private service: ClienteService) { }

  ngOnInit(): void {
    this.service.getClientes().subscribe((data) => {  
      this.dataSource.data = data;
       console.log(data); 
    });
  }

}
