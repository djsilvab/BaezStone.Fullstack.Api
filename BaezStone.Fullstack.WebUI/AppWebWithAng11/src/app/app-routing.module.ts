import { NgModule } from '@angular/core';
import { PreloadAllModules, RouterModule, Routes } from '@angular/router';
import { ClientesComponent } from './clientes/clientes.component';

const routes: Routes = [
  { path: '', redirectTo: '/clientes', pathMatch: 'full' },
  { path: 'clientes', component: ClientesComponent, data: { title: 'Clientes'} },
  { path: '**', redirectTo : '/clientes' }
];

@NgModule({
  imports: [RouterModule.forRoot(routes, {
    scrollPositionRestoration: 'top', // Add this line to enable scroll position restoration,
    preloadingStrategy: PreloadAllModules // Add this line to enable preloading of lazy-loaded modules
  })],
  exports: [RouterModule]
})
export class AppRoutingModule { }
